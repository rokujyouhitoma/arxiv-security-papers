;;; =======================================================================
;;; ULisp Pure Scheme Fast C-ABI Runtime: c99_fast_rt.scm
;;; Implements fast segregated-free-list / mmap-arena allocator,
;;; SWAR 8-byte memcmp, and fast-path variadic snprintf directly as
;;; Scheme-constructed L_c_ast for ULisp's Sema -> MIR -> Pass 133 (-O2)
;;; -> Pass 140/143/144a ELF64 pipeline (zero C sources, zero host tools).
;;;
;;; Conforms to ULisp self-hosting rules (zero local set!, 2-arg arith).
;;; =======================================================================

;;; -----------------------------------------------------------------------
;;; 1. Pure Scheme S-Expression AST Constructors (L_c_ast)
;;; -----------------------------------------------------------------------

(define (%rt-base-specs ty)
  (case ty
    ((void)    '(void))
    ((i8)      '(signed char))
    ((u8)      '(unsigned char))
    ((i16)     '(short))
    ((u16)     '(unsigned short))
    ((i32)     '(int))
    ((u32)     '(unsigned int))
    ((i64)     '(long))
    ((u64)     '(unsigned long))
    ((f64)     '(double))
    ((va-list) '((c-typedef-name __builtin_va_list)))
    (else      '(long))))

(define (%rt-wrap-decl ty inner-decl)
  (cond
    ((symbol? ty)
     (cons (%rt-base-specs ty) inner-decl))
    ((and (pair? ty) (eq? (car ty) 'ptr))
     (%rt-wrap-decl (cadr ty)
                    (list 'c-ptr-declarator '(*) inner-decl)))
    ((and (pair? ty) (eq? (car ty) 'arr))
     (%rt-wrap-decl (cadr ty)
                    (list 'c-arr-declarator
                          inner-decl
                          (if (caddr ty) (rt-i (caddr ty)) #f))))
    (else
     (cons (%rt-base-specs ty) inner-decl))))

(define (rt-tname ty)
  (let ((w (%rt-wrap-decl ty #f)))
    (list 'c-type-name (car w) (cdr w))))

(define (rt-var sym)
  (list 'c-var-ref sym #f))

(define (rt-i n)
  (if (< n 0)
      (list 'c-unop 'neg (list 'c-const (number->string (- 0 n))))
      (list 'c-const (number->string n))))

(define (rt-u64 n)
  (list 'c-const (string-append (number->string n) "UL")))

(define (rt-u64-s s)
  (list 'c-const s))

(define (rt-f64 s)
  (list 'c-const s))

(define (rt-ch ch)
  (list 'c-const (number->string (char->integer ch))))

(define (rt-str s)
  (list 'c-str (string-append "\"" s "\"")))

(define (rt-cast ty expr)
  (list 'c-cast (rt-tname ty) expr))

(define (rt-bin op a b)
  (list 'c-binop op a b))

(define (rt-un op a)
  (list 'c-unop op a))

(define (rt-asg op lhs rhs)
  (list 'c-assign op lhs rhs))

(define (rt-set! lhs rhs)
  (list 'c-expr-stmt (list 'c-assign '= lhs rhs)))

(define (rt-stmt expr)
  (list 'c-expr-stmt expr))

(define (rt-idx arr i)
  (list 'c-index arr i))

(define (rt-deref p)
  (list 'c-unop 'deref p))

(define (rt-addr x)
  (list 'c-unop 'addr x))

(define (rt-call fn-sym args)
  (cons 'c-call (cons (rt-var fn-sym) args)))

(define (rt-tern c t e)
  (list 'c-ternary c t e))

(define (rt-block stmts)
  (cons 'c-block stmts))

(define (rt-if c t)
  (list 'c-if c t))

(define (rt-if-else c t e)
  (list 'c-if c t e))

(define (rt-while c body)
  (list 'c-while c body))

(define (rt-ret expr)
  (list 'c-return expr))

(define (rt-label sym stmt)
  (list 'c-label sym stmt))

(define (rt-goto sym)
  (list 'c-goto sym))

(define (rt-break)
  '(c-break))

(define (rt-continue)
  '(c-continue))

(define (rt-local sym ty init)
  (let ((w (%rt-wrap-decl ty (list 'c-decl-id sym))))
    (list 'c-decl (car w) (list (list 'c-init-decl (cdr w) init)))))

(define (rt-param sym ty)
  (if sym
      (let ((w (%rt-wrap-decl ty (list 'c-decl-id sym))))
        (list 'c-param (car w) (cdr w)))
      (let ((w (%rt-wrap-decl ty #f)))
        (list 'c-param (car w) (cdr w)))))

(define (rt-param-list params variadic?)
  (if (and (null? params) (not variadic?))
      (list 'c-param-list (list (list 'c-param '(void) #f)) #f)
      (list 'c-param-list
            (map (lambda (p) (rt-param (car p) (cdr p))) params)
            (if variadic? #t #f))))

(define (rt-extern-fn sym ret-ty params variadic?)
  (let* ((fn-core (list 'c-fn-declarator (list 'c-decl-id sym)
                        (rt-param-list params variadic?)))
         (w (%rt-wrap-decl ret-ty fn-core)))
    (list 'c-decl (cons 'extern (car w)) (list (list 'c-init-decl (cdr w) #f)))))

(define (rt-fn storage sym ret-ty params variadic? body-stmts)
  (let* ((fn-core (list 'c-fn-declarator (list 'c-decl-id sym)
                        (rt-param-list params variadic?)))
         (w (%rt-wrap-decl ret-ty fn-core)))
    (list 'c-fn-def sym (append storage (car w)) (cdr w) #f (rt-block body-stmts))))

(define (rt-global storage sym ty init)
  (let ((w (%rt-wrap-decl ty (list 'c-decl-id sym))))
    (list 'c-decl (append storage (car w)) (list (list 'c-init-decl (cdr w) init)))))

(define (rt-va-start ap-sym last-sym)
  (rt-stmt (rt-call '__builtin_va_start (list (rt-var ap-sym) (rt-var last-sym)))))

(define (rt-va-end ap-sym)
  (rt-stmt (rt-call '__builtin_va_end (list (rt-var ap-sym)))))

(define (rt-va-arg ap-sym ty)
  (list 'c-va-arg (rt-var ap-sym) (rt-tname ty)))

;;; -----------------------------------------------------------------------
;;; 2. Allocator, memcmp, and snprintf AST Module Builder
;;; -----------------------------------------------------------------------

(define *rt-cls-sizes*
  '(16   32   48   64   80   96   112  128
    144  160  176  192  208  224  240  256
    320  384  448  512  640  768  896  1024
    1280 1536 1792 2048 2560 3072 3584 4096
    8192 16384 32768 65536))

(define (%rt-map-failed)
  (rt-cast '(ptr void) (rt-i -1)))

(define (%rt-hdr-ptr p-expr)
  (rt-bin '- (rt-cast '(ptr u64) p-expr) (rt-i 2)))

(define (%rt-set-errno! code)
  (rt-set! (rt-deref (rt-call '__errno_location '())) (rt-i code)))

(define (%rt-lock-if mt-sym)
  (rt-if (rt-var mt-sym)
         (rt-stmt (rt-call '__lock (list (rt-var 'u_alloc_lock))))))

(define (%rt-unlock-if mt-sym)
  (rt-if (rt-var mt-sym)
         (rt-stmt (rt-call '__unlock (list (rt-var 'u_alloc_lock))))))

;; Scan decimal width modifier helper for snprintf Pass 1 and Pass 2
(define (%rt-read-width-var p-sym w-sym)
  (rt-while (rt-bin 'land
                    (rt-bin '>= (rt-deref (rt-var p-sym)) (rt-ch #\0))
                    (rt-bin '<= (rt-deref (rt-var p-sym)) (rt-ch #\9)))
            (rt-block
             (list
              (rt-set! (rt-var w-sym)
                       (rt-bin '+
                               (rt-bin '* (rt-var w-sym) (rt-i 10))
                               (rt-bin '- (rt-deref (rt-var p-sym)) (rt-ch #\0))))
              (rt-stmt (rt-un 'pre++ (rt-var p-sym)))))))

;; Generate 200-byte digit-pair lookup initializer ('0','0'..'9','9')
(define (%rt-make-digits2-init-list)
  (let loop ((i 99) (acc '()))
    (if (< i 0)
        acc
        (let ((d0 (+ 48 (quotient i 10)))
              (d1 (+ 48 (modulo i 10))))
          (loop (- i 1)
                (cons (list 'c-init-item #f (rt-i d0))
                      (cons (list 'c-init-item #f (rt-i d1)) acc)))))))

;; Helper AST statement emitting 100-based pair from u into tmp[k++] and updating u -> cq
(define (%rt-emit-pair-step u-sym tmp-sym k-sym)
  (rt-block
    (list
      (rt-local 'cq 'u32
                (rt-cast 'u32
                         (rt-bin '>>
                                 (rt-bin '* (rt-cast 'u64 (rt-var u-sym))
                                         (rt-u64-s "0x51eb851fULL"))
                                 (rt-i 37))))
      (rt-local 'rem 'u32
                (rt-bin '- (rt-var u-sym) (rt-bin '* (rt-var 'cq) (rt-u32 100))))
      (rt-local 'p2 'u32 (rt-bin '* (rt-var 'rem) (rt-u32 2)))
      (rt-set! (rt-idx (rt-var tmp-sym) (rt-var k-sym))
               (rt-idx (rt-var 'u_digits2) (rt-bin '+ (rt-var 'p2) (rt-u32 1))))
      (rt-stmt (rt-un 'pre++ (rt-var k-sym)))
      (rt-set! (rt-idx (rt-var tmp-sym) (rt-var k-sym))
               (rt-idx (rt-var 'u_digits2) (rt-var 'p2)))
      (rt-stmt (rt-un 'pre++ (rt-var k-sym)))
      (rt-set! (rt-var u-sym) (rt-var 'cq)))))

(define (rt-u32 n)
  (list 'c-const (string-append (number->string n) "U")))

(define (%rt-emit-u64-to-tmp uv-expr tmp-sym k-sym)
  (rt-if-else (rt-bin '< uv-expr (rt-u64 1000000000))
    (rt-block
      (list
        (rt-local 'u_loc 'u32 (rt-cast 'u32 uv-expr))
        (rt-set! (rt-var k-sym) (rt-i 0))
        (rt-while (rt-bin '>= (rt-var 'u_loc) (rt-u32 100))
          (%rt-emit-pair-step 'u_loc tmp-sym k-sym))
        (rt-if-else (rt-bin '>= (rt-var 'u_loc) (rt-u32 10))
          (rt-block
            (list
              (rt-local 'p2_loc 'u32 (rt-bin '* (rt-var 'u_loc) (rt-u32 2)))
              (rt-set! (rt-idx (rt-var tmp-sym) (rt-var k-sym))
                       (rt-idx (rt-var 'u_digits2) (rt-bin '+ (rt-var 'p2_loc) (rt-u32 1))))
              (rt-stmt (rt-un 'pre++ (rt-var k-sym)))
              (rt-set! (rt-idx (rt-var tmp-sym) (rt-var k-sym))
                       (rt-idx (rt-var 'u_digits2) (rt-var 'p2_loc)))
              (rt-stmt (rt-un 'pre++ (rt-var k-sym)))))
          (rt-block
            (list
              (rt-set! (rt-idx (rt-var tmp-sym) (rt-var k-sym))
                       (rt-cast 'i8 (rt-bin '+ (rt-ch #\0) (rt-cast 'i32 (rt-var 'u_loc)))))
              (rt-stmt (rt-un 'pre++ (rt-var k-sym))))))))
    (rt-set! (rt-var k-sym)
             (rt-call 'u_fmt_u64_big_to_tmp (list (rt-var tmp-sym) uv-expr)))))

(define (%rt-emit-inline-i64-snprintf sv-sym s-sym n-sym)
  (rt-block
    (list
      (rt-if (rt-bin 'land
                     (rt-bin '>= (rt-var n-sym) (rt-u64 24))
                     (rt-bin 'land
                             (rt-bin '> (rt-var sv-sym) (rt-i -1000000000))
                             (rt-bin '< (rt-var sv-sym) (rt-i 1000000000))))
        (rt-block
          (list
            (rt-local 'fbuf '(arr i8 16) #f)
            (rt-local 'fk 'i32 (rt-i 0))
            (rt-local 'fpos 'u64 (rt-u64 0))
            (rt-local 'fu 'u32 (rt-u32 0))
            (rt-if-else (rt-bin '< (rt-var sv-sym) (rt-i 0))
              (rt-block
                (list
                  (rt-set! (rt-idx (rt-var s-sym) (rt-u64 0)) (rt-ch #\-))
                  (rt-set! (rt-var 'fpos) (rt-u64 1))
                  (rt-set! (rt-var 'fu)
                           (rt-cast 'u32 (rt-bin '- (rt-i 0) (rt-var sv-sym))))))
              (rt-set! (rt-var 'fu) (rt-cast 'u32 (rt-var sv-sym))))
            (rt-while (rt-bin '>= (rt-var 'fu) (rt-u32 100))
              (%rt-emit-pair-step 'fu 'fbuf 'fk))
            (rt-if-else (rt-bin '>= (rt-var 'fu) (rt-u32 10))
              (rt-block
                (list
                  (rt-local 'fp2 'u32 (rt-bin '* (rt-var 'fu) (rt-u32 2)))
                  (rt-set! (rt-idx (rt-var 'fbuf) (rt-var 'fk))
                           (rt-idx (rt-var 'u_digits2) (rt-bin '+ (rt-var 'fp2) (rt-u32 1))))
                  (rt-stmt (rt-un 'pre++ (rt-var 'fk)))
                  (rt-set! (rt-idx (rt-var 'fbuf) (rt-var 'fk))
                           (rt-idx (rt-var 'u_digits2) (rt-var 'fp2)))
                  (rt-stmt (rt-un 'pre++ (rt-var 'fk)))))
              (rt-block
                (list
                  (rt-set! (rt-idx (rt-var 'fbuf) (rt-var 'fk))
                           (rt-cast 'i8 (rt-bin '+ (rt-ch #\0) (rt-cast 'i32 (rt-var 'fu)))))
                  (rt-stmt (rt-un 'pre++ (rt-var 'fk))))))
            (rt-local 'ftot 'i32 (rt-bin '+ (rt-var 'fk) (rt-cast 'i32 (rt-var 'fpos))))
            (rt-while (rt-bin '> (rt-var 'fk) (rt-i 0))
              (rt-block
                (list
                  (rt-stmt (rt-un 'pre-- (rt-var 'fk)))
                  (rt-set! (rt-idx (rt-var s-sym) (rt-var 'fpos))
                           (rt-idx (rt-var 'fbuf) (rt-var 'fk)))
                  (rt-stmt (rt-un 'pre++ (rt-var 'fpos))))))
            (rt-set! (rt-idx (rt-var s-sym) (rt-var 'fpos)) (rt-i 0))
            (rt-ret (rt-var 'ftot)))))
      (rt-ret (rt-call 'u_fmt_i64_snprintf
                       (list (rt-var s-sym) (rt-var n-sym) (rt-var sv-sym)))))))

(define (build-c99-fast-rt-ast)
  (list 'c-translation-unit
    ;; External musl symbols (resolved from libc.a at static link)
    (rt-extern-fn '__errno_location '(ptr i32) '() #f)
    (rt-extern-fn '__lock 'void '((#f . (ptr i32))) #f)
    (rt-extern-fn '__unlock 'void '((#f . (ptr i32))) #f)
    (rt-global '(extern) '__libc '(arr i8 4) #f)
    (rt-extern-fn '__mmap '(ptr void)
                  '((#f . (ptr void)) (#f . u64) (#f . i32) (#f . i32) (#f . i32) (#f . i64)) #f)
    (rt-extern-fn '__mremap '(ptr void)
                  '((#f . (ptr void)) (#f . u64) (#f . u64) (#f . i32)) #f)
    (rt-extern-fn '__munmap 'i32 '((#f . (ptr void)) (#f . u64)) #f)
    (rt-extern-fn 'vsnprintf 'i32
                  '((#f . (ptr i8)) (#f . u64) (#f . (ptr i8)) (#f . va-list)) #f)

    ;; Size class table & allocator globals (36 classes up to 64KB, 1MB mmap arena, 64-slot large cache up to 16MB/32MB)
    (rt-global '(static const) 'u_cls_sizes '(arr u32 36)
               (list 'c-init-list
                     (map (lambda (v) (list 'c-init-item #f (rt-i v))) *rt-cls-sizes*)))
    (rt-global '(static const) 'u_digits2 '(arr i8 200)
               (list 'c-init-list (%rt-make-digits2-init-list)))
    (rt-global '(static const) 'u_pow10_d '(arr f64 7)
               (list 'c-init-list
                     (map (lambda (s) (list 'c-init-item #f (rt-f64 s)))
                          '("1.0" "10.0" "100.0" "1000.0" "10000.0" "100000.0" "1000000.0"))))
    (rt-global '(static const) 'u_pow10_u '(arr u64 7)
               (list 'c-init-list
                     (map (lambda (v) (list 'c-init-item #f (rt-u64 v)))
                          '(1 10 100 1000 10000 100000 1000000))))
    (rt-global '(static) 'u_alloc_lock '(arr i32 1) #f)
    (rt-global '(static) 'u_flist '(arr (ptr void) 36) #f)
    (rt-global '(static) 'u_arena_cur '(ptr i8) #f)
    (rt-global '(static) 'u_arena_end '(ptr i8) #f)
    (rt-global '(static) 'u_lcache_base '(arr (ptr void) 64) #f)
    (rt-global '(static) 'u_lcache_len '(arr u64 64) #f)
    (rt-global '(static) 'u_lcache_n 'i32 #f)
    (rt-global '(static) 'u_lcache_bytes 'u64 #f)
    (rt-global '() '__malloc_replaced 'i32 #f)
    (rt-global '() '__aligned_alloc_replaced 'i32 #f)

    ;; Fast scalar/SWAR memcpy(void *dst, const void *src, size_t n) -> void *
    (rt-fn '() 'memcpy '(ptr void) '((dst . (ptr void)) (src . (ptr void)) (n . u64)) #f
      (list
        (rt-local 'd '(ptr u8) (rt-cast '(ptr u8) (rt-var 'dst)))
        (rt-local 's '(ptr u8) (rt-cast '(ptr u8) (rt-var 'src)))
        (rt-if (rt-bin '<= (rt-var 'n) (rt-u64 8))
          (rt-block
            (list
              (rt-if (rt-bin '== (rt-var 'n) (rt-u64 1))
                (rt-block
                  (list
                    (rt-set! (rt-deref (rt-var 'd)) (rt-deref (rt-var 's)))
                    (rt-ret (rt-var 'dst)))))
              (rt-if (rt-bin '>= (rt-var 'n) (rt-u64 4))
                (rt-block
                  (list
                    (rt-set! (rt-deref (rt-cast '(ptr u32) (rt-var 'd)))
                             (rt-deref (rt-cast '(ptr u32) (rt-var 's))))
                    (rt-set! (rt-deref (rt-cast '(ptr u32) (rt-bin '- (rt-bin '+ (rt-var 'd) (rt-var 'n)) (rt-u64 4))))
                             (rt-deref (rt-cast '(ptr u32) (rt-bin '- (rt-bin '+ (rt-var 's) (rt-var 'n)) (rt-u64 4)))))
                    (rt-ret (rt-var 'dst)))))
              (rt-if (rt-bin '>= (rt-var 'n) (rt-u64 2))
                (rt-block
                  (list
                    (rt-set! (rt-deref (rt-cast '(ptr u16) (rt-var 'd)))
                             (rt-deref (rt-cast '(ptr u16) (rt-var 's))))
                    (rt-set! (rt-deref (rt-cast '(ptr u16) (rt-bin '- (rt-bin '+ (rt-var 'd) (rt-var 'n)) (rt-u64 2))))
                             (rt-deref (rt-cast '(ptr u16) (rt-bin '- (rt-bin '+ (rt-var 's) (rt-var 'n)) (rt-u64 2))))))))
              (rt-ret (rt-var 'dst)))))
        (rt-if (rt-bin '<= (rt-var 'n) (rt-u64 16))
          (rt-block
            (list
              (rt-set! (rt-deref (rt-cast '(ptr u64) (rt-var 'd)))
                       (rt-deref (rt-cast '(ptr u64) (rt-var 's))))
              (rt-set! (rt-deref (rt-cast '(ptr u64) (rt-bin '- (rt-bin '+ (rt-var 'd) (rt-var 'n)) (rt-u64 8))))
                       (rt-deref (rt-cast '(ptr u64) (rt-bin '- (rt-bin '+ (rt-var 's) (rt-var 'n)) (rt-u64 8)))))
              (rt-ret (rt-var 'dst)))))
        (rt-if (rt-bin '<= (rt-var 'n) (rt-u64 32))
          (rt-block
            (list
              (rt-set! (rt-deref (rt-cast '(ptr u64) (rt-var 'd)))
                       (rt-deref (rt-cast '(ptr u64) (rt-var 's))))
              (rt-set! (rt-deref (rt-cast '(ptr u64) (rt-bin '+ (rt-var 'd) (rt-u64 8))))
                       (rt-deref (rt-cast '(ptr u64) (rt-bin '+ (rt-var 's) (rt-u64 8)))))
              (rt-set! (rt-deref (rt-cast '(ptr u64) (rt-bin '- (rt-bin '+ (rt-var 'd) (rt-var 'n)) (rt-u64 16))))
                       (rt-deref (rt-cast '(ptr u64) (rt-bin '- (rt-bin '+ (rt-var 's) (rt-var 'n)) (rt-u64 16)))))
              (rt-set! (rt-deref (rt-cast '(ptr u64) (rt-bin '- (rt-bin '+ (rt-var 'd) (rt-var 'n)) (rt-u64 8))))
                       (rt-deref (rt-cast '(ptr u64) (rt-bin '- (rt-bin '+ (rt-var 's) (rt-var 'n)) (rt-u64 8)))))
              (rt-ret (rt-var 'dst)))))
        (rt-local 'dend '(ptr u8) (rt-bin '+ (rt-var 'd) (rt-var 'n)))
        (rt-local 'send '(ptr u8) (rt-bin '+ (rt-var 's) (rt-var 'n)))
        (rt-while (rt-bin '> (rt-var 'n) (rt-u64 32))
          (rt-block
            (list
              (rt-set! (rt-deref (rt-cast '(ptr u64) (rt-var 'd)))
                       (rt-deref (rt-cast '(ptr u64) (rt-var 's))))
              (rt-set! (rt-deref (rt-cast '(ptr u64) (rt-bin '+ (rt-var 'd) (rt-u64 8))))
                       (rt-deref (rt-cast '(ptr u64) (rt-bin '+ (rt-var 's) (rt-u64 8)))))
              (rt-set! (rt-deref (rt-cast '(ptr u64) (rt-bin '+ (rt-var 'd) (rt-u64 16))))
                       (rt-deref (rt-cast '(ptr u64) (rt-bin '+ (rt-var 's) (rt-u64 16)))))
              (rt-set! (rt-deref (rt-cast '(ptr u64) (rt-bin '+ (rt-var 'd) (rt-u64 24))))
                       (rt-deref (rt-cast '(ptr u64) (rt-bin '+ (rt-var 's) (rt-u64 24)))))
              (rt-stmt (rt-asg '+= (rt-var 'd) (rt-i 32)))
              (rt-stmt (rt-asg '+= (rt-var 's) (rt-i 32)))
              (rt-stmt (rt-asg '-= (rt-var 'n) (rt-u64 32))))))
        (rt-set! (rt-deref (rt-cast '(ptr u64) (rt-bin '- (rt-var 'dend) (rt-i 32))))
                 (rt-deref (rt-cast '(ptr u64) (rt-bin '- (rt-var 'send) (rt-i 32)))))
        (rt-set! (rt-deref (rt-cast '(ptr u64) (rt-bin '- (rt-var 'dend) (rt-i 24))))
                 (rt-deref (rt-cast '(ptr u64) (rt-bin '- (rt-var 'send) (rt-i 24)))))
        (rt-set! (rt-deref (rt-cast '(ptr u64) (rt-bin '- (rt-var 'dend) (rt-i 16))))
                 (rt-deref (rt-cast '(ptr u64) (rt-bin '- (rt-var 'send) (rt-i 16)))))
        (rt-set! (rt-deref (rt-cast '(ptr u64) (rt-bin '- (rt-var 'dend) (rt-i 8))))
                 (rt-deref (rt-cast '(ptr u64) (rt-bin '- (rt-var 'send) (rt-i 8)))))
        (rt-ret (rt-var 'dst))))

    ;; Fast scalar/SWAR memset(void *dst, int c, size_t n) -> void *
    (rt-fn '() 'memset '(ptr void) '((dst . (ptr void)) (c . i32) (n . u64)) #f
      (list
        (rt-local 'd '(ptr u8) (rt-cast '(ptr u8) (rt-var 'dst)))
        (rt-local 'b 'u8 (rt-cast 'u8 (rt-var 'c)))
        (rt-if (rt-bin '<= (rt-var 'n) (rt-u64 8))
          (rt-block
            (list
              (rt-if (rt-bin '== (rt-var 'n) (rt-u64 1))
                (rt-block
                  (list
                    (rt-set! (rt-deref (rt-var 'd)) (rt-var 'b))
                    (rt-ret (rt-var 'dst)))))
              (rt-if (rt-bin '== (rt-var 'n) (rt-u64 0))
                     (rt-ret (rt-var 'dst)))
              (rt-local 'v32 'u32 (rt-bin '* (rt-cast 'u32 (rt-var 'b)) (rt-cast 'u32 (rt-i 16843009))))
              (rt-if (rt-bin '>= (rt-var 'n) (rt-u64 4))
                (rt-block
                  (list
                    (rt-set! (rt-deref (rt-cast '(ptr u32) (rt-var 'd))) (rt-var 'v32))
                    (rt-set! (rt-deref (rt-cast '(ptr u32) (rt-bin '- (rt-bin '+ (rt-var 'd) (rt-var 'n)) (rt-u64 4))))
                             (rt-var 'v32))
                    (rt-ret (rt-var 'dst)))))
              (rt-set! (rt-deref (rt-cast '(ptr u16) (rt-var 'd))) (rt-cast 'u16 (rt-var 'v32)))
              (rt-set! (rt-deref (rt-cast '(ptr u16) (rt-bin '- (rt-bin '+ (rt-var 'd) (rt-var 'n)) (rt-u64 2))))
                       (rt-cast 'u16 (rt-var 'v32)))
              (rt-ret (rt-var 'dst)))))
        (rt-local 'v64 'u64 (rt-bin '* (rt-cast 'u64 (rt-var 'b)) (rt-u64 72340172838076673)))
        (rt-if (rt-bin '<= (rt-var 'n) (rt-u64 16))
          (rt-block
            (list
              (rt-set! (rt-deref (rt-cast '(ptr u64) (rt-var 'd))) (rt-var 'v64))
              (rt-set! (rt-deref (rt-cast '(ptr u64) (rt-bin '- (rt-bin '+ (rt-var 'd) (rt-var 'n)) (rt-u64 8))))
                       (rt-var 'v64))
              (rt-ret (rt-var 'dst)))))
        (rt-if (rt-bin '<= (rt-var 'n) (rt-u64 32))
          (rt-block
            (list
              (rt-set! (rt-deref (rt-cast '(ptr u64) (rt-var 'd))) (rt-var 'v64))
              (rt-set! (rt-deref (rt-cast '(ptr u64) (rt-bin '+ (rt-var 'd) (rt-u64 8)))) (rt-var 'v64))
              (rt-set! (rt-deref (rt-cast '(ptr u64) (rt-bin '- (rt-bin '+ (rt-var 'd) (rt-var 'n)) (rt-u64 16))))
                       (rt-var 'v64))
              (rt-set! (rt-deref (rt-cast '(ptr u64) (rt-bin '- (rt-bin '+ (rt-var 'd) (rt-var 'n)) (rt-u64 8))))
                       (rt-var 'v64))
              (rt-ret (rt-var 'dst)))))
        (rt-local 'dend '(ptr u8) (rt-bin '+ (rt-var 'd) (rt-var 'n)))
        (rt-while (rt-bin '> (rt-var 'n) (rt-u64 32))
          (rt-block
            (list
              (rt-set! (rt-deref (rt-cast '(ptr u64) (rt-var 'd))) (rt-var 'v64))
              (rt-set! (rt-deref (rt-cast '(ptr u64) (rt-bin '+ (rt-var 'd) (rt-u64 8)))) (rt-var 'v64))
              (rt-set! (rt-deref (rt-cast '(ptr u64) (rt-bin '+ (rt-var 'd) (rt-u64 16)))) (rt-var 'v64))
              (rt-set! (rt-deref (rt-cast '(ptr u64) (rt-bin '+ (rt-var 'd) (rt-u64 24)))) (rt-var 'v64))
              (rt-stmt (rt-asg '+= (rt-var 'd) (rt-i 32)))
              (rt-stmt (rt-asg '-= (rt-var 'n) (rt-u64 32))))))
        (rt-set! (rt-deref (rt-cast '(ptr u64) (rt-bin '- (rt-var 'dend) (rt-i 32)))) (rt-var 'v64))
        (rt-set! (rt-deref (rt-cast '(ptr u64) (rt-bin '- (rt-var 'dend) (rt-i 24)))) (rt-var 'v64))
        (rt-set! (rt-deref (rt-cast '(ptr u64) (rt-bin '- (rt-var 'dend) (rt-i 16)))) (rt-var 'v64))
        (rt-set! (rt-deref (rt-cast '(ptr u64) (rt-bin '- (rt-var 'dend) (rt-i 8)))) (rt-var 'v64))
        (rt-ret (rt-var 'dst))))

    ;; u_size_to_class(unsigned long n) -> int
    (rt-fn '(static inline) 'u_size_to_class 'i32 '((n . u64)) #f
      (list
        (rt-if (rt-bin '<= (rt-var 'n) (rt-u64 16))
               (rt-ret (rt-i 0)))
        (rt-if (rt-bin '<= (rt-var 'n) (rt-u64 256))
               (rt-ret (rt-cast 'i32 (rt-bin '>> (rt-bin '- (rt-var 'n) (rt-u64 1)) (rt-i 4)))))
        (rt-if (rt-bin '<= (rt-var 'n) (rt-u64 512))
               (rt-ret (rt-bin '+ (rt-i 16)
                               (rt-cast 'i32 (rt-bin '>> (rt-bin '- (rt-var 'n) (rt-u64 257)) (rt-i 6))))))
        (rt-if (rt-bin '<= (rt-var 'n) (rt-u64 1024))
               (rt-ret (rt-bin '+ (rt-i 20)
                               (rt-cast 'i32 (rt-bin '>> (rt-bin '- (rt-var 'n) (rt-u64 513)) (rt-i 7))))))
        (rt-if (rt-bin '<= (rt-var 'n) (rt-u64 2048))
               (rt-ret (rt-bin '+ (rt-i 24)
                               (rt-cast 'i32 (rt-bin '>> (rt-bin '- (rt-var 'n) (rt-u64 1025)) (rt-i 8))))))
        (rt-if (rt-bin '<= (rt-var 'n) (rt-u64 4096))
               (rt-ret (rt-bin '+ (rt-i 28)
                               (rt-cast 'i32 (rt-bin '>> (rt-bin '- (rt-var 'n) (rt-u64 2049)) (rt-i 9))))))
        (rt-if (rt-bin '<= (rt-var 'n) (rt-u64 8192))
               (rt-ret (rt-i 32)))
        (rt-if (rt-bin '<= (rt-var 'n) (rt-u64 16384))
               (rt-ret (rt-i 33)))
        (rt-if (rt-bin '<= (rt-var 'n) (rt-u64 32768))
               (rt-ret (rt-i 34)))
        (rt-ret (rt-i 35))))

    ;; u_alloc_large_raw(unsigned long need, unsigned long *out_len) -> void *
    (rt-fn '(static inline) 'u_alloc_large_raw '(ptr void) '((need . u64) (out_len . (ptr u64))) #f
      (list
        (rt-if (rt-bin 'land (rt-bin '<= (rt-var 'need) (rt-u64 16777216))
                       (rt-bin '> (rt-var 'u_lcache_n) (rt-i 0)))
          (rt-block
            (list
              (rt-local 'best 'i32 (rt-i -1))
              (rt-local 'best_len 'u64 (rt-u64 0))
              (rt-local 'i 'i32 (rt-i 0))
              (rt-while (rt-bin '< (rt-var 'i) (rt-var 'u_lcache_n))
                (rt-block
                  (list
                    (rt-local 'clen 'u64 (rt-idx (rt-var 'u_lcache_len) (rt-var 'i)))
                    (rt-if (rt-bin 'land (rt-bin '>= (rt-var 'clen) (rt-var 'need))
                                   (rt-bin '<= (rt-var 'clen) (rt-bin '* (rt-var 'need) (rt-u64 2))))
                      (rt-if (rt-bin 'lor (rt-bin '< (rt-var 'best) (rt-i 0))
                                     (rt-bin '< (rt-var 'clen) (rt-var 'best_len)))
                        (rt-block
                          (list
                            (rt-set! (rt-var 'best) (rt-var 'i))
                            (rt-set! (rt-var 'best_len) (rt-var 'clen))))))
                    (rt-stmt (rt-un 'pre++ (rt-var 'i))))))
              (rt-if (rt-bin '>= (rt-var 'best) (rt-i 0))
                (rt-block
                  (list
                    (rt-local 'p '(ptr void) (rt-idx (rt-var 'u_lcache_base) (rt-var 'best)))
                    (rt-stmt (rt-asg '-= (rt-var 'u_lcache_bytes) (rt-var 'best_len)))
                    (rt-stmt (rt-un 'pre-- (rt-var 'u_lcache_n)))
                    (rt-if (rt-bin '!= (rt-var 'best) (rt-var 'u_lcache_n))
                      (rt-block
                        (list
                          (rt-set! (rt-idx (rt-var 'u_lcache_base) (rt-var 'best))
                                   (rt-idx (rt-var 'u_lcache_base) (rt-var 'u_lcache_n)))
                          (rt-set! (rt-idx (rt-var 'u_lcache_len) (rt-var 'best))
                                   (rt-idx (rt-var 'u_lcache_len) (rt-var 'u_lcache_n))))))
                    (rt-set! (rt-deref (rt-var 'out_len)) (rt-var 'best_len))
                    (rt-ret (rt-var 'p))))))))
        ;; __mmap(0, need, PROT_READ|PROT_WRITE=3, MAP_PRIVATE|MAP_ANONYMOUS=34, -1, 0)
        (rt-local 'm '(ptr void)
                  (rt-call '__mmap (list (rt-cast '(ptr void) (rt-i 0)) (rt-var 'need)
                                         (rt-i 3) (rt-i 34) (rt-i -1) (rt-i 0))))
        (rt-if (rt-bin '== (rt-var 'm) (%rt-map-failed))
               (rt-ret (rt-cast '(ptr void) (rt-i 0))))
        (rt-set! (rt-deref (rt-var 'out_len)) (rt-var 'need))
        (rt-ret (rt-var 'm))))

    ;; u_free_large_raw(void *base, unsigned long len) -> void
    (rt-fn '(static inline) 'u_free_large_raw 'void '((base . (ptr void)) (len . u64)) #f
      (list
        (rt-if (rt-bin 'land
                       (rt-bin 'land (rt-bin '<= (rt-var 'len) (rt-u64 16777216))
                               (rt-bin '< (rt-var 'u_lcache_n) (rt-i 64)))
                       (rt-bin '<= (rt-bin '+ (rt-var 'u_lcache_bytes) (rt-var 'len)) (rt-u64 33554432)))
          (rt-block
            (list
              (rt-set! (rt-idx (rt-var 'u_lcache_base) (rt-var 'u_lcache_n)) (rt-var 'base))
              (rt-set! (rt-idx (rt-var 'u_lcache_len) (rt-var 'u_lcache_n)) (rt-var 'len))
              (rt-stmt (rt-asg '+= (rt-var 'u_lcache_bytes) (rt-var 'len)))
              (rt-stmt (rt-un 'pre++ (rt-var 'u_lcache_n)))
              (rt-ret #f))))
        (rt-stmt (rt-call '__munmap (list (rt-var 'base) (rt-var 'len))))
        (rt-ret #f)))

    ;; u_malloc_small(unsigned long n) -> void *
    (rt-fn '(static inline) 'u_malloc_small '(ptr void) '((n . u64)) #f
      (list
        (rt-local 'cls 'i32 (rt-call 'u_size_to_class (list (rt-var 'n))))
        (rt-local 'p '(ptr void) (rt-idx (rt-var 'u_flist) (rt-var 'cls)))
        (rt-if (rt-var 'p)
          (rt-block
            (list
              (rt-set! (rt-idx (rt-var 'u_flist) (rt-var 'cls))
                       (rt-deref (rt-cast '(ptr (ptr void)) (rt-var 'p))))
              (rt-local 'h '(ptr u64) (%rt-hdr-ptr (rt-var 'p)))
              (rt-set! (rt-idx (rt-var 'h) (rt-i 1)) (rt-var 'n))
              (rt-ret (rt-var 'p)))))
        (rt-local 'pay 'u64 (rt-cast 'u64 (rt-idx (rt-var 'u_cls_sizes) (rt-var 'cls))))
        (rt-local 'step 'u64 (rt-bin '+ (rt-u64 16) (rt-var 'pay)))
        (rt-local 'rem 'u64 (rt-cast 'u64 (rt-bin '- (rt-var 'u_arena_end) (rt-var 'u_arena_cur))))
        (rt-if (rt-bin '< (rt-var 'rem) (rt-var 'step))
          (rt-block
            (list
              (rt-while (rt-bin '>= (rt-var 'rem) (rt-u64 32))
                (rt-block
                  (list
                    (rt-local 'rpay 'u64 (rt-bin '- (rt-var 'rem) (rt-u64 16)))
                    (rt-local 'rcls 'i32
                              (rt-tern (rt-bin '<= (rt-var 'rpay) (rt-u64 65536))
                                       (rt-call 'u_size_to_class (list (rt-var 'rpay)))
                                       (rt-i 35)))
                    (rt-if (rt-bin 'land (rt-bin '> (rt-cast 'u64 (rt-idx (rt-var 'u_cls_sizes) (rt-var 'rcls)))
                                                 (rt-var 'rpay))
                                   (rt-bin '> (rt-var 'rcls) (rt-i 0)))
                           (rt-stmt (rt-un 'pre-- (rt-var 'rcls))))
                    (rt-local 'rstep 'u64
                              (rt-bin '+ (rt-u64 16)
                                      (rt-cast 'u64 (rt-idx (rt-var 'u_cls_sizes) (rt-var 'rcls)))))
                    (rt-if (rt-bin '> (rt-var 'rstep) (rt-var 'rem))
                           (rt-break))
                    (rt-local 'rh '(ptr u64) (rt-cast '(ptr u64) (rt-var 'u_arena_cur)))
                    (rt-set! (rt-idx (rt-var 'rh) (rt-i 0)) (rt-cast 'u64 (rt-var 'rcls)))
                    (rt-set! (rt-idx (rt-var 'rh) (rt-i 1)) (rt-u64 0))
                    (rt-local 'rp '(ptr void) (rt-cast '(ptr void) (rt-bin '+ (rt-var 'u_arena_cur) (rt-i 16))))
                    (rt-set! (rt-deref (rt-cast '(ptr (ptr void)) (rt-var 'rp)))
                             (rt-idx (rt-var 'u_flist) (rt-var 'rcls)))
                    (rt-set! (rt-idx (rt-var 'u_flist) (rt-var 'rcls)) (rt-var 'rp))
                    (rt-stmt (rt-asg '+= (rt-var 'u_arena_cur) (rt-var 'rstep)))
                    (rt-stmt (rt-asg '-= (rt-var 'rem) (rt-var 'rstep))))))
              (rt-local 'na '(ptr i8)
                        (rt-cast '(ptr i8)
                                 (rt-call '__mmap (list (rt-cast '(ptr void) (rt-i 0)) (rt-u64 2097152)
                                                        (rt-i 3) (rt-i 34) (rt-i -1) (rt-i 0)))))
              (rt-if (rt-bin '== (rt-cast '(ptr void) (rt-var 'na)) (%rt-map-failed))
                (rt-block
                  (list
                    (%rt-set-errno! 12)
                    (rt-ret (rt-cast '(ptr void) (rt-i 0))))))
              (rt-set! (rt-var 'u_arena_cur) (rt-var 'na))
              (rt-set! (rt-var 'u_arena_end) (rt-bin '+ (rt-var 'na) (rt-u64 2097152))))))
        (rt-local 'nh '(ptr u64) (rt-cast '(ptr u64) (rt-var 'u_arena_cur)))
        (rt-set! (rt-idx (rt-var 'nh) (rt-i 0)) (rt-cast 'u64 (rt-var 'cls)))
        (rt-set! (rt-idx (rt-var 'nh) (rt-i 1)) (rt-var 'n))
        (rt-local 'res '(ptr void) (rt-cast '(ptr void) (rt-bin '+ (rt-var 'u_arena_cur) (rt-i 16))))
        (rt-stmt (rt-asg '+= (rt-var 'u_arena_cur) (rt-var 'step)))
        (rt-ret (rt-var 'res))))

    ;; __ulisp_rt_malloc_slow(size_t n) -> void * (non-static to prevent inlining into malloc leaf)
    (rt-fn '() '__ulisp_rt_malloc_slow '(ptr void) '((n . u64)) #f
      (list
        ;; (SIZE_MAX >> 1) - 8192 = 9223372036854767615UL
        (rt-if (rt-bin '> (rt-var 'n) (rt-u64 9223372036854767615))
          (rt-block
            (list
              (%rt-set-errno! 12)
              (rt-ret (rt-cast '(ptr void) (rt-i 0))))))
        (rt-local 'mt 'i32 (rt-cast 'i32 (rt-idx (rt-var '__libc) (rt-i 3))))
        (%rt-lock-if 'mt)
        (rt-local 'res '(ptr void) (rt-cast '(ptr void) (rt-i 0)))
        (rt-if-else (rt-bin '<= (rt-var 'n) (rt-u64 65536))
          (rt-set! (rt-var 'res) (rt-call 'u_malloc_small (list (rt-var 'n))))
          (rt-block
            (list
              (rt-local 'need 'u64
                        (rt-bin 'bit-and
                                (rt-bin '+ (rt-var 'n) (rt-u64 4111))
                                (rt-un 'bit-not (rt-u64 4095))))
              (rt-local 'got 'u64 (rt-u64 0))
              (rt-local 'base '(ptr void)
                        (rt-call 'u_alloc_large_raw (list (rt-var 'need) (rt-addr (rt-var 'got)))))
              (rt-if (rt-un 'lnot (rt-var 'base))
                (rt-block
                  (list
                    (%rt-unlock-if 'mt)
                    (%rt-set-errno! 12)
                    (rt-ret (rt-cast '(ptr void) (rt-i 0))))))
              (rt-local 'h '(ptr u64) (rt-cast '(ptr u64) (rt-var 'base)))
              (rt-set! (rt-idx (rt-var 'h) (rt-i 0)) (rt-bin 'bit-or (rt-var 'got) (rt-u64 1)))
              (rt-set! (rt-idx (rt-var 'h) (rt-i 1)) (rt-var 'n))
              (rt-set! (rt-var 'res)
                       (rt-cast '(ptr void)
                                (rt-bin '+ (rt-cast '(ptr i8) (rt-var 'base)) (rt-i 16)))))))
        (%rt-unlock-if 'mt)
        (rt-ret (rt-var 'res))))

    ;; malloc(size_t n) -> void * (zero-push single-threaded leaf fast path + tail call to slow)
    (rt-fn '() 'malloc '(ptr void) '((n . u64)) #f
      (list
        (rt-local 'nm1 'u64 (rt-bin '- (rt-var 'n) (rt-u64 1)))
        (rt-if (rt-bin 'land (rt-bin '< (rt-var 'nm1) (rt-u64 256))
                       (rt-bin '== (rt-cast 'i32 (rt-idx (rt-var '__libc) (rt-i 3))) (rt-i 0)))
          (rt-block
            (list
              (rt-local 'cls0 'u64 (rt-bin '>> (rt-var 'nm1) (rt-i 4)))
              (rt-local 'p0 '(ptr void) (rt-idx (rt-var 'u_flist) (rt-var 'cls0)))
              (rt-if (rt-var 'p0)
                (rt-block
                  (list
                    (rt-set! (rt-idx (rt-var 'u_flist) (rt-var 'cls0))
                             (rt-deref (rt-cast '(ptr (ptr void)) (rt-var 'p0))))
                    (rt-set! (rt-idx (rt-cast '(ptr u64) (rt-var 'p0)) (rt-i -1)) (rt-var 'n))
                    (rt-ret (rt-var 'p0)))))
              (rt-local 'cur0 '(ptr i8) (rt-var 'u_arena_cur))
              (rt-local 'step0 'u64 (rt-bin '<< (rt-bin '+ (rt-var 'cls0) (rt-u64 2)) (rt-i 4)))
              (rt-if (rt-bin '>= (rt-cast 'u64 (rt-bin '- (rt-var 'u_arena_end) (rt-var 'cur0))) (rt-var 'step0))
                (rt-block
                  (list
                    (rt-set! (rt-idx (rt-cast '(ptr u64) (rt-var 'cur0)) (rt-i 0)) (rt-var 'cls0))
                    (rt-set! (rt-idx (rt-cast '(ptr u64) (rt-var 'cur0)) (rt-i 1)) (rt-var 'n))
                    (rt-set! (rt-var 'u_arena_cur) (rt-bin '+ (rt-var 'cur0) (rt-var 'step0)))
                    (rt-ret (rt-cast '(ptr void) (rt-bin '+ (rt-var 'cur0) (rt-i 16)))))))
              (rt-ret (rt-call '__ulisp_rt_malloc_slow (list (rt-var 'n)))))))
        (rt-if (rt-bin 'land (rt-bin '<= (rt-var 'n) (rt-u64 4096))
                       (rt-bin '== (rt-cast 'i32 (rt-idx (rt-var '__libc) (rt-i 3))) (rt-i 0)))
          (rt-block
            (list
              (rt-local 'cls 'u64
                        (rt-tern (rt-bin '<= (rt-var 'n) (rt-u64 16))
                                 (rt-u64 0)
                                 (rt-tern (rt-bin '<= (rt-var 'n) (rt-u64 256))
                                          (rt-bin '>> (rt-bin '- (rt-var 'n) (rt-u64 1)) (rt-i 4))
                                          (rt-tern (rt-bin '<= (rt-var 'n) (rt-u64 512))
                                                   (rt-bin '+ (rt-u64 16)
                                                           (rt-bin '>> (rt-bin '- (rt-var 'n) (rt-u64 257)) (rt-i 6)))
                                                   (rt-tern (rt-bin '<= (rt-var 'n) (rt-u64 1024))
                                                            (rt-bin '+ (rt-u64 20)
                                                                    (rt-bin '>> (rt-bin '- (rt-var 'n) (rt-u64 513)) (rt-i 7)))
                                                            (rt-tern (rt-bin '<= (rt-var 'n) (rt-u64 2048))
                                                                     (rt-bin '+ (rt-u64 24)
                                                                             (rt-bin '>> (rt-bin '- (rt-var 'n) (rt-u64 1025)) (rt-i 8)))
                                                                     (rt-bin '+ (rt-u64 28)
                                                                             (rt-bin '>> (rt-bin '- (rt-var 'n) (rt-u64 2049)) (rt-i 9)))))))))
              (rt-local 'p '(ptr void) (rt-idx (rt-var 'u_flist) (rt-var 'cls)))
              (rt-if (rt-var 'p)
                (rt-block
                  (list
                    (rt-set! (rt-idx (rt-var 'u_flist) (rt-var 'cls))
                             (rt-deref (rt-cast '(ptr (ptr void)) (rt-var 'p))))
                    (rt-set! (rt-idx (rt-cast '(ptr u64) (rt-var 'p)) (rt-i -1)) (rt-var 'n))
                    (rt-ret (rt-var 'p)))))
              (rt-local 'cur '(ptr i8) (rt-var 'u_arena_cur))
              (rt-local 'step 'u64
                        (rt-bin '+ (rt-u64 16)
                                (rt-cast 'u64 (rt-idx (rt-var 'u_cls_sizes) (rt-var 'cls)))))
              (rt-if (rt-bin '>= (rt-cast 'u64 (rt-bin '- (rt-var 'u_arena_end) (rt-var 'cur))) (rt-var 'step))
                (rt-block
                  (list
                    (rt-set! (rt-idx (rt-cast '(ptr u64) (rt-var 'cur)) (rt-i 0)) (rt-var 'cls))
                    (rt-set! (rt-idx (rt-cast '(ptr u64) (rt-var 'cur)) (rt-i 1)) (rt-var 'n))
                    (rt-set! (rt-var 'u_arena_cur) (rt-bin '+ (rt-var 'cur) (rt-var 'step)))
                    (rt-ret (rt-cast '(ptr void) (rt-bin '+ (rt-var 'cur) (rt-i 16))))))))))
        (rt-ret (rt-call '__ulisp_rt_malloc_slow (list (rt-var 'n))))))

    ;; __libc_malloc_impl(size_t n) -> void *
    (rt-fn '() '__libc_malloc_impl '(ptr void) '((n . u64)) #f
      (list (rt-ret (rt-call 'malloc (list (rt-var 'n))))))

    ;; __ulisp_rt_free_slow(void *p) -> void (non-static)
    (rt-fn '() '__ulisp_rt_free_slow 'void '((p . (ptr void))) #f
      (list
        (rt-local 'h '(ptr u64) (%rt-hdr-ptr (rt-var 'p)))
        (rt-local 'tag 'u64 (rt-idx (rt-var 'h) (rt-i 0)))
        (rt-local 'mt 'i32 (rt-cast 'i32 (rt-idx (rt-var '__libc) (rt-i 3))))
        (%rt-lock-if 'mt)
        (rt-if-else (rt-bin '< (rt-var 'tag) (rt-u64 36))
          (rt-block
            (list
              (rt-set! (rt-deref (rt-cast '(ptr (ptr void)) (rt-var 'p)))
                       (rt-idx (rt-var 'u_flist) (rt-var 'tag)))
              (rt-set! (rt-idx (rt-var 'u_flist) (rt-var 'tag)) (rt-var 'p))))
          (rt-if-else (rt-bin 'bit-and (rt-var 'tag) (rt-u64 2))
            (rt-block
              (list
                (rt-local 'map_len 'u64 (rt-bin 'bit-and (rt-var 'tag) (rt-un 'bit-not (rt-u64 3))))
                (rt-local 'base '(ptr void)
                          (rt-cast '(ptr void)
                                   (rt-bin '- (rt-cast '(ptr i8) (rt-var 'p))
                                           (rt-idx (rt-var 'h) (rt-i 1)))))
                (rt-stmt (rt-call '__munmap (list (rt-var 'base) (rt-var 'map_len))))))
            (rt-block
              (list
                (rt-local 'map_len 'u64 (rt-bin 'bit-and (rt-var 'tag) (rt-un 'bit-not (rt-u64 1))))
                (rt-stmt (rt-call 'u_free_large_raw (list (rt-cast '(ptr void) (rt-var 'h))
                                                          (rt-var 'map_len))))))))
        (%rt-unlock-if 'mt)
        (rt-ret #f)))

    ;; free(void *p) -> void (zero-push single-threaded leaf fast path + tail call to slow)
    (rt-fn '() 'free 'void '((p . (ptr void))) #f
      (list
        (rt-if (rt-var 'p)
          (rt-block
            (list
              (rt-local 'h '(ptr u64) (%rt-hdr-ptr (rt-var 'p)))
              (rt-local 'tag 'u64 (rt-idx (rt-var 'h) (rt-i 0)))
              (rt-if (rt-bin 'land (rt-bin '< (rt-var 'tag) (rt-u64 36))
                             (rt-bin '== (rt-cast 'i32 (rt-idx (rt-var '__libc) (rt-i 3))) (rt-i 0)))
                (rt-block
                  (list
                    (rt-set! (rt-deref (rt-cast '(ptr (ptr void)) (rt-var 'p)))
                             (rt-idx (rt-var 'u_flist) (rt-var 'tag)))
                    (rt-set! (rt-idx (rt-var 'u_flist) (rt-var 'tag)) (rt-var 'p))
                    (rt-ret #f))))
              (rt-stmt (rt-call '__ulisp_rt_free_slow (list (rt-var 'p)))))))
        (rt-ret #f)))

    ;; __libc_free(void *p) -> void
    (rt-fn '() '__libc_free 'void '((p . (ptr void))) #f
      (list (rt-stmt (rt-call 'free (list (rt-var 'p)))) (rt-ret #f)))

    ;; __ulisp_rt_realloc_free(void *p) -> void * (non-static tail helper)
    (rt-fn '() '__ulisp_rt_realloc_free '(ptr void) '((p . (ptr void))) #f
      (list
        (rt-stmt (rt-call 'free (list (rt-var 'p))))
        (rt-ret (rt-cast '(ptr void) (rt-i 0)))))

    ;; __ulisp_rt_realloc_slow(void *p, size_t n) -> void * (non-static)
    (rt-fn '() '__ulisp_rt_realloc_slow '(ptr void) '((p . (ptr void)) (n . u64)) #f
      (list
        (rt-if (rt-bin '== (rt-var 'n) (rt-u64 0))
          (rt-block
            (list
              (rt-stmt (rt-call 'free (list (rt-var 'p))))
              (rt-ret (rt-cast '(ptr void) (rt-i 0))))))
        (rt-if (rt-bin '> (rt-var 'n) (rt-u64 9223372036854767615))
          (rt-block
            (list
              (%rt-set-errno! 12)
              (rt-ret (rt-cast '(ptr void) (rt-i 0))))))
        (rt-local 'h '(ptr u64) (%rt-hdr-ptr (rt-var 'p)))
        (rt-local 'tag 'u64 (rt-idx (rt-var 'h) (rt-i 0)))
        (rt-if (rt-bin '< (rt-var 'tag) (rt-u64 36))
          (rt-block
            (list
              (rt-local 'cap 'u64 (rt-cast 'u64 (rt-idx (rt-var 'u_cls_sizes) (rt-var 'tag))))
              (rt-if (rt-bin 'land (rt-bin '<= (rt-var 'n) (rt-var 'cap))
                             (rt-bin '>= (rt-var 'n) (rt-bin '>> (rt-var 'cap) (rt-i 1))))
                (rt-block
                  (list
                    (rt-set! (rt-idx (rt-var 'h) (rt-i 1)) (rt-var 'n))
                    (rt-ret (rt-var 'p)))))
              (rt-local 'copy_len 'u64 (rt-idx (rt-var 'h) (rt-i 1)))
              (rt-if (rt-bin '> (rt-var 'copy_len) (rt-var 'cap))
                     (rt-set! (rt-var 'copy_len) (rt-var 'cap)))
              (rt-if (rt-bin '< (rt-var 'n) (rt-var 'copy_len))
                     (rt-set! (rt-var 'copy_len) (rt-var 'n)))
              (rt-local 'np '(ptr void) (rt-call '__libc_malloc_impl (list (rt-var 'n))))
              (rt-if (rt-un 'lnot (rt-var 'np))
                     (rt-ret (rt-cast '(ptr void) (rt-i 0))))
              (rt-stmt (rt-call 'memcpy (list (rt-var 'np) (rt-var 'p) (rt-var 'copy_len))))
              (rt-stmt (rt-call '__libc_free (list (rt-var 'p))))
              (rt-ret (rt-var 'np)))))
        (rt-if (rt-bin 'bit-and (rt-var 'tag) (rt-u64 2))
          (rt-block
            (list
              (rt-local 'map_len 'u64 (rt-bin 'bit-and (rt-var 'tag) (rt-un 'bit-not (rt-u64 3))))
              (rt-local 'old_off 'u64 (rt-idx (rt-var 'h) (rt-i 1)))
              (rt-local 'old_cap 'u64 (rt-bin '- (rt-var 'map_len) (rt-var 'old_off)))
              (rt-local 'copy_len 'u64
                        (rt-tern (rt-bin '< (rt-var 'old_cap) (rt-var 'n))
                                 (rt-var 'old_cap) (rt-var 'n)))
              (rt-local 'np '(ptr void) (rt-call '__libc_malloc_impl (list (rt-var 'n))))
              (rt-if (rt-un 'lnot (rt-var 'np))
                     (rt-ret (rt-cast '(ptr void) (rt-i 0))))
              (rt-stmt (rt-call 'memcpy (list (rt-var 'np) (rt-var 'p) (rt-var 'copy_len))))
              (rt-stmt (rt-call '__libc_free (list (rt-var 'p))))
              (rt-ret (rt-var 'np)))))
        (rt-local 'old_map 'u64 (rt-bin 'bit-and (rt-var 'tag) (rt-un 'bit-not (rt-u64 1))))
        (rt-local 'old_cap 'u64 (rt-bin '- (rt-var 'old_map) (rt-u64 16)))
        (rt-if (rt-bin '<= (rt-var 'n) (rt-u64 65536))
          (rt-block
            (list
              (rt-local 'np '(ptr void) (rt-call '__libc_malloc_impl (list (rt-var 'n))))
              (rt-if (rt-un 'lnot (rt-var 'np))
                     (rt-ret (rt-cast '(ptr void) (rt-i 0))))
              (rt-stmt (rt-call 'memcpy (list (rt-var 'np) (rt-var 'p) (rt-var 'n))))
              (rt-stmt (rt-call '__libc_free (list (rt-var 'p))))
              (rt-ret (rt-var 'np)))))
        (rt-local 'need 'u64
                  (rt-bin 'bit-and
                          (rt-bin '+ (rt-var 'n) (rt-u64 4111))
                          (rt-un 'bit-not (rt-u64 4095))))
        (rt-if (rt-bin 'lor (rt-bin '== (rt-var 'need) (rt-var 'old_map))
                       (rt-bin 'land (rt-bin '<= (rt-var 'n) (rt-var 'old_cap))
                               (rt-bin '>= (rt-var 'need) (rt-bin '>> (rt-var 'old_map) (rt-i 1)))))
          (rt-block
            (list
              (rt-set! (rt-idx (rt-var 'h) (rt-i 1)) (rt-var 'n))
              (rt-ret (rt-var 'p)))))
        ;; MREMAP_MAYMOVE = 1 (with 2x growth rounding up to 4MB old_map)
        (rt-local 'grow_map 'u64 (rt-var 'need))
        (rt-if (rt-bin 'land (rt-bin '> (rt-var 'need) (rt-var 'old_map))
                       (rt-bin '<= (rt-var 'old_map) (rt-u64 4194304)))
          (rt-block
            (list
              (rt-local 'dbl_map 'u64 (rt-bin '* (rt-var 'old_map) (rt-u64 2)))
              (rt-if (rt-bin '> (rt-var 'dbl_map) (rt-var 'need))
                     (rt-set! (rt-var 'grow_map) (rt-var 'dbl_map))))))
        (rt-local 'nb '(ptr void)
                  (rt-call '__mremap (list (rt-cast '(ptr void) (rt-var 'h))
                                           (rt-var 'old_map) (rt-var 'grow_map) (rt-i 1))))
        (rt-if (rt-bin '!= (rt-var 'nb) (%rt-map-failed))
          (rt-block
            (list
              (rt-local 'nh '(ptr u64) (rt-cast '(ptr u64) (rt-var 'nb)))
              (rt-set! (rt-idx (rt-var 'nh) (rt-i 0)) (rt-bin 'bit-or (rt-var 'grow_map) (rt-u64 1)))
              (rt-set! (rt-idx (rt-var 'nh) (rt-i 1)) (rt-var 'n))
              (rt-ret (rt-cast '(ptr void) (rt-bin '+ (rt-cast '(ptr i8) (rt-var 'nb)) (rt-i 16)))))))
        (rt-local 'np2 '(ptr void) (rt-call '__libc_malloc_impl (list (rt-var 'n))))
        (rt-if (rt-un 'lnot (rt-var 'np2))
               (rt-ret (rt-cast '(ptr void) (rt-i 0))))
        (rt-stmt (rt-call 'memcpy
                          (list (rt-var 'np2) (rt-var 'p)
                                (rt-tern (rt-bin '< (rt-var 'n) (rt-var 'old_cap))
                                         (rt-var 'n) (rt-var 'old_cap)))))
        (rt-stmt (rt-call '__libc_free (list (rt-var 'p))))
        (rt-ret (rt-var 'np2))))

    ;; realloc(void *p, size_t n) -> void * (zero-push fast in-place shrink/grow + tail calls)
    (rt-fn '() 'realloc '(ptr void) '((p . (ptr void)) (n . u64)) #f
      (list
        (rt-if (rt-un 'lnot (rt-var 'p))
          (rt-block
            (list
              (rt-local 'nm1 'u64 (rt-bin '- (rt-var 'n) (rt-u64 1)))
              (rt-if (rt-bin 'land (rt-bin '< (rt-var 'nm1) (rt-u64 256))
                             (rt-bin '== (rt-cast 'i32 (rt-idx (rt-var '__libc) (rt-i 3))) (rt-i 0)))
                (rt-block
                  (list
                    (rt-local 'cls0 'u64 (rt-bin '>> (rt-var 'nm1) (rt-i 4)))
                    (rt-local 'p0 '(ptr void) (rt-idx (rt-var 'u_flist) (rt-var 'cls0)))
                    (rt-if (rt-var 'p0)
                      (rt-block
                        (list
                          (rt-set! (rt-idx (rt-var 'u_flist) (rt-var 'cls0))
                                   (rt-deref (rt-cast '(ptr (ptr void)) (rt-var 'p0))))
                          (rt-set! (rt-idx (rt-cast '(ptr u64) (rt-var 'p0)) (rt-i -1)) (rt-var 'n))
                          (rt-ret (rt-var 'p0))))))))
              (rt-ret (rt-call 'malloc (list (rt-var 'n)))))))
        (rt-local 'h '(ptr u64) (%rt-hdr-ptr (rt-var 'p)))
        (rt-local 'tag 'u64 (rt-idx (rt-var 'h) (rt-i 0)))
        (rt-if (rt-bin '< (rt-var 'tag) (rt-u64 36))
          (rt-block
            (list
              (rt-local 'cap 'u64 (rt-cast 'u64 (rt-idx (rt-var 'u_cls_sizes) (rt-var 'tag))))
              (rt-if (rt-bin 'land (rt-bin '<= (rt-var 'n) (rt-var 'cap))
                             (rt-bin '>= (rt-var 'n) (rt-bin '>> (rt-var 'cap) (rt-i 1))))
                (rt-block
                  (list
                    (rt-set! (rt-idx (rt-var 'h) (rt-i 1)) (rt-var 'n))
                    (rt-ret (rt-var 'p))))))))
        (rt-ret (rt-call '__ulisp_rt_realloc_slow (list (rt-var 'p) (rt-var 'n))))))

    ;; __libc_realloc(void *p, size_t n) -> void *
    (rt-fn '() '__libc_realloc '(ptr void) '((p . (ptr void)) (n . u64)) #f
      (list (rt-ret (rt-call 'realloc (list (rt-var 'p) (rt-var 'n))))))

    ;; aligned_alloc(size_t align, size_t len) -> void *
    (rt-fn '() 'aligned_alloc '(ptr void) '((align . u64) (len . u64)) #f
      (list
        (rt-if (rt-bin 'lor (rt-bin '< (rt-var 'align) (rt-u64 8))
                       (rt-bin '!= (rt-bin 'bit-and (rt-var 'align)
                                            (rt-bin '- (rt-var 'align) (rt-u64 1)))
                               (rt-u64 0)))
          (rt-block
            (list
              (%rt-set-errno! 22) ; EINVAL
              (rt-ret (rt-cast '(ptr void) (rt-i 0))))))
        (rt-if (rt-bin '> (rt-var 'len)
                       (rt-bin '- (rt-u64 9223372036854767615) (rt-var 'align)))
          (rt-block
            (list
              (%rt-set-errno! 12) ; ENOMEM
              (rt-ret (rt-cast '(ptr void) (rt-i 0))))))
        (rt-if (rt-bin '<= (rt-var 'align) (rt-u64 16))
               (rt-ret (rt-call '__libc_malloc_impl (list (rt-var 'len)))))
        (rt-local 'total 'u64
                  (rt-bin 'bit-and
                          (rt-bin '+ (rt-bin '+ (rt-var 'align) (rt-var 'len)) (rt-u64 4095))
                          (rt-un 'bit-not (rt-u64 4095))))
        (rt-local 'raw '(ptr i8)
                  (rt-cast '(ptr i8)
                           (rt-call '__mmap (list (rt-cast '(ptr void) (rt-i 0)) (rt-var 'total)
                                                  (rt-i 3) (rt-i 34) (rt-i -1) (rt-i 0)))))
        (rt-if (rt-bin '== (rt-cast '(ptr void) (rt-var 'raw)) (%rt-map-failed))
          (rt-block
            (list
              (%rt-set-errno! 12)
              (rt-ret (rt-cast '(ptr void) (rt-i 0))))))
        (rt-local 'addr 'u64
                  (rt-bin 'bit-and
                          (rt-bin '+ (rt-cast 'u64 (rt-var 'raw))
                                  (rt-bin '- (rt-var 'align) (rt-u64 1)))
                          (rt-un 'bit-not (rt-bin '- (rt-var 'align) (rt-u64 1)))))
        (rt-if (rt-bin '< (rt-bin '- (rt-var 'addr) (rt-cast 'u64 (rt-var 'raw))) (rt-u64 16))
               (rt-stmt (rt-asg '+= (rt-var 'addr) (rt-var 'align))))
        (rt-local 'off 'u64 (rt-bin '- (rt-var 'addr) (rt-cast 'u64 (rt-var 'raw))))
        (rt-if (rt-bin '> (rt-bin '+ (rt-var 'off) (rt-var 'len)) (rt-var 'total))
          (rt-block
            (list
              (rt-stmt (rt-call '__munmap (list (rt-cast '(ptr void) (rt-var 'raw)) (rt-var 'total))))
              (rt-set! (rt-var 'total)
                       (rt-bin 'bit-and
                               (rt-bin '+ (rt-bin '+ (rt-var 'off) (rt-var 'len)) (rt-u64 4095))
                               (rt-un 'bit-not (rt-u64 4095))))
              (rt-set! (rt-var 'raw)
                       (rt-cast '(ptr i8)
                                (rt-call '__mmap (list (rt-cast '(ptr void) (rt-i 0)) (rt-var 'total)
                                                       (rt-i 3) (rt-i 34) (rt-i -1) (rt-i 0)))))
              (rt-if (rt-bin '== (rt-cast '(ptr void) (rt-var 'raw)) (%rt-map-failed))
                (rt-block
                  (list
                    (%rt-set-errno! 12)
                    (rt-ret (rt-cast '(ptr void) (rt-i 0))))))
              (rt-set! (rt-var 'addr)
                       (rt-bin 'bit-and
                               (rt-bin '+ (rt-cast 'u64 (rt-var 'raw))
                                       (rt-bin '- (rt-var 'align) (rt-u64 1)))
                               (rt-un 'bit-not (rt-bin '- (rt-var 'align) (rt-u64 1)))))
              (rt-if (rt-bin '< (rt-bin '- (rt-var 'addr) (rt-cast 'u64 (rt-var 'raw))) (rt-u64 16))
                     (rt-stmt (rt-asg '+= (rt-var 'addr) (rt-var 'align))))
              (rt-set! (rt-var 'off) (rt-bin '- (rt-var 'addr) (rt-cast 'u64 (rt-var 'raw)))))))
        (rt-local 'h '(ptr u64) (%rt-hdr-ptr (rt-cast '(ptr void) (rt-var 'addr))))
        (rt-set! (rt-idx (rt-var 'h) (rt-i 0)) (rt-bin 'bit-or (rt-var 'total) (rt-u64 3)))
        (rt-set! (rt-idx (rt-var 'h) (rt-i 1)) (rt-var 'off))
        (rt-ret (rt-cast '(ptr void) (rt-var 'addr)))))

    ;; malloc_usable_size(void *p) -> size_t
    (rt-fn '() 'malloc_usable_size 'u64 '((p . (ptr void))) #f
      (list
        (rt-if (rt-un 'lnot (rt-var 'p))
               (rt-ret (rt-u64 0)))
        (rt-local 'h '(ptr u64) (%rt-hdr-ptr (rt-var 'p)))
        (rt-local 'tag 'u64 (rt-idx (rt-var 'h) (rt-i 0)))
        (rt-if (rt-bin '< (rt-var 'tag) (rt-u64 36))
               (rt-ret (rt-cast 'u64 (rt-idx (rt-var 'u_cls_sizes) (rt-var 'tag)))))
        (rt-if (rt-bin 'bit-and (rt-var 'tag) (rt-u64 2))
               (rt-ret (rt-bin '- (rt-bin 'bit-and (rt-var 'tag) (rt-un 'bit-not (rt-u64 3)))
                               (rt-idx (rt-var 'h) (rt-i 1)))))
        (rt-ret (rt-bin '- (rt-bin 'bit-and (rt-var 'tag) (rt-un 'bit-not (rt-u64 1)))
                        (rt-u64 16)))))

    ;; Stub hooks required by musl internal linkage
    (rt-fn '() '__malloc_donate 'void '((start . (ptr i8)) (end . (ptr i8))) #f
      (list (rt-stmt (rt-var 'start)) (rt-stmt (rt-var 'end)) (rt-ret #f)))

    (rt-fn '() '__malloc_atfork 'void '((who . i32)) #f
      (list (rt-stmt (rt-var 'who)) (rt-ret #f)))

    (rt-fn '() '__malloc_allzerop 'i32 '((p . (ptr void))) #f
      (list (rt-stmt (rt-var 'p)) (rt-ret (rt-i 0))))

    ;; SWAR 8-byte memcmp(const void *vl, const void *vr, size_t n) -> int
    (rt-fn '() 'memcmp 'i32 '((vl . (ptr void)) (vr . (ptr void)) (n . u64)) #f
      (list
        (rt-local 'l '(ptr u8) (rt-cast '(ptr u8) (rt-var 'vl)))
        (rt-local 'r '(ptr u8) (rt-cast '(ptr u8) (rt-var 'vr)))
        (rt-while (rt-bin '>= (rt-var 'n) (rt-u64 8))
          (rt-block
            (list
              (rt-if (rt-bin '!=
                             (rt-deref (rt-cast '(ptr u64) (rt-var 'l)))
                             (rt-deref (rt-cast '(ptr u64) (rt-var 'r))))
                     (rt-break))
              (rt-stmt (rt-asg '+= (rt-var 'l) (rt-i 8)))
              (rt-stmt (rt-asg '+= (rt-var 'r) (rt-i 8)))
              (rt-stmt (rt-asg '-= (rt-var 'n) (rt-u64 8))))))
        (rt-while (rt-bin 'land (rt-var 'n)
                          (rt-bin '== (rt-deref (rt-var 'l)) (rt-deref (rt-var 'r))))
          (rt-block
            (list
              (rt-stmt (rt-un 'pre-- (rt-var 'n)))
              (rt-stmt (rt-un 'pre++ (rt-var 'l)))
              (rt-stmt (rt-un 'pre++ (rt-var 'r))))))
        (rt-ret (rt-tern (rt-var 'n)
                         (rt-bin '-
                                 (rt-cast 'i32 (rt-deref (rt-var 'l)))
                                 (rt-cast 'i32 (rt-deref (rt-var 'r))))
                         (rt-i 0)))))

    ;; Branchless abs(int x) -> int
    (rt-fn '() 'abs 'i32 '((x . i32)) #f
      (list
        (rt-local 'm 'i32 (rt-bin '>> (rt-var 'x) (rt-i 31)))
        (rt-ret (rt-bin '- (rt-bin 'bit-xor (rt-var 'x) (rt-var 'm)) (rt-var 'm)))))

    ;; Page-safe SWAR 8-byte strcmp(const char *s1, const char *s2) -> int
    (rt-fn '() 'strcmp 'i32 '((s1 . (ptr i8)) (s2 . (ptr i8))) #f
      (list
        (rt-if (rt-bin '== (rt-var 's1) (rt-var 's2))
          (rt-ret (rt-i 0)))
        (rt-local 'l '(ptr u8) (rt-cast '(ptr u8) (rt-var 's1)))
        (rt-local 'r '(ptr u8) (rt-cast '(ptr u8) (rt-var 's2)))
        (rt-while (rt-bin 'land
                          (rt-bin '<= (rt-bin 'bit-and (rt-cast 'u64 (rt-var 'l)) (rt-u64 4095)) (rt-u64 4088))
                          (rt-bin '<= (rt-bin 'bit-and (rt-cast 'u64 (rt-var 'r)) (rt-u64 4095)) (rt-u64 4088)))
          (rt-block
            (list
              (rt-local 'w1 'u64 (rt-deref (rt-cast '(ptr u64) (rt-var 'l))))
              (rt-local 'w2 'u64 (rt-deref (rt-cast '(ptr u64) (rt-var 'r))))
              (rt-local 'hz 'u64
                        (rt-bin 'bit-and
                                (rt-bin 'bit-and
                                        (rt-bin '- (rt-var 'w1) (rt-u64-s "0x0101010101010101ULL"))
                                        (rt-un 'bit-not (rt-var 'w1)))
                                (rt-u64-s "0x8080808080808080ULL")))
              (rt-if (rt-bin 'lor
                             (rt-bin '!= (rt-var 'w1) (rt-var 'w2))
                             (rt-bin '!= (rt-var 'hz) (rt-u64 0)))
                (rt-break))
              (rt-stmt (rt-asg '+= (rt-var 'l) (rt-i 8)))
              (rt-stmt (rt-asg '+= (rt-var 'r) (rt-i 8))))))
        (rt-while (rt-bin 'land
                          (rt-bin '== (rt-deref (rt-var 'l)) (rt-deref (rt-var 'r)))
                          (rt-bin '!= (rt-deref (rt-var 'l)) (rt-i 0)))
          (rt-block
            (list
              (rt-stmt (rt-un 'pre++ (rt-var 'l)))
              (rt-stmt (rt-un 'pre++ (rt-var 'r))))))
        (rt-ret (rt-bin '-
                        (rt-cast 'i32 (rt-deref (rt-var 'l)))
                        (rt-cast 'i32 (rt-deref (rt-var 'r)))))))

    ;; Page-safe SWAR 8-byte strlen(const char *s) -> size_t
    (rt-fn '() 'strlen 'u64 '((s . (ptr i8))) #f
      (list
        (rt-local 'p '(ptr u8) (rt-cast '(ptr u8) (rt-var 's)))
        (rt-local 'start 'u64 (rt-cast 'u64 (rt-var 's)))
        (rt-while (rt-i 1)
          (rt-block
            (list
              (rt-while (rt-bin '<= (rt-bin 'bit-and (rt-cast 'u64 (rt-var 'p)) (rt-u64 4095)) (rt-u64 4088))
                (rt-block
                  (list
                    (rt-local 'w 'u64 (rt-deref (rt-cast '(ptr u64) (rt-var 'p))))
                    (rt-local 'hz 'u64
                              (rt-bin 'bit-and
                                      (rt-bin 'bit-and
                                              (rt-bin '- (rt-var 'w) (rt-u64-s "0x0101010101010101ULL"))
                                              (rt-un 'bit-not (rt-var 'w)))
                                      (rt-u64-s "0x8080808080808080ULL")))
                    (rt-if (rt-bin '!= (rt-var 'hz) (rt-u64 0))
                      (rt-block
                        (list
                          (rt-while (rt-bin '!= (rt-deref (rt-var 'p)) (rt-i 0))
                            (rt-stmt (rt-un 'pre++ (rt-var 'p))))
                          (rt-ret (rt-bin '- (rt-cast 'u64 (rt-var 'p)) (rt-var 'start))))))
                    (rt-stmt (rt-asg '+= (rt-var 'p) (rt-i 8))))))
              (rt-while (rt-bin '> (rt-bin 'bit-and (rt-cast 'u64 (rt-var 'p)) (rt-u64 4095)) (rt-u64 4088))
                (rt-block
                  (list
                    (rt-if (rt-bin '== (rt-deref (rt-var 'p)) (rt-i 0))
                      (rt-ret (rt-bin '- (rt-cast 'u64 (rt-var 'p)) (rt-var 'start))))
                    (rt-stmt (rt-un 'pre++ (rt-var 'p)))))))))))

    ;; Cold helper: format u64 >= 1e9 in reverse decimal into tmp[0..k-1]
    (rt-fn '(static) 'u_fmt_u64_big_to_tmp 'i32 '((tmp . (ptr i8)) (uv . u64)) #f
      (list
        (rt-local 'k 'i32 (rt-i 0))
        (rt-while (rt-bin '>= (rt-var 'uv) (rt-u64 1000000000))
          (rt-block
            (list
              (rt-local 'q 'u64 (rt-bin '/ (rt-var 'uv) (rt-u64 1000000000)))
              (rt-local 'cu 'u32
                        (rt-cast 'u32
                                 (rt-bin '- (rt-var 'uv)
                                         (rt-bin '* (rt-var 'q) (rt-u64 1000000000)))))
              (%rt-emit-pair-step 'cu 'tmp 'k)
              (%rt-emit-pair-step 'cu 'tmp 'k)
              (%rt-emit-pair-step 'cu 'tmp 'k)
              (%rt-emit-pair-step 'cu 'tmp 'k)
              (rt-set! (rt-idx (rt-var 'tmp) (rt-var 'k))
                       (rt-cast 'i8 (rt-bin '+ (rt-ch #\0) (rt-cast 'i32 (rt-var 'cu)))))
              (rt-stmt (rt-un 'pre++ (rt-var 'k)))
              (rt-set! (rt-var 'uv) (rt-var 'q)))))
        (rt-local 'u 'u32 (rt-cast 'u32 (rt-var 'uv)))
        (rt-while (rt-bin '>= (rt-var 'u) (rt-u32 100))
          (%rt-emit-pair-step 'u 'tmp 'k))
        (rt-if-else (rt-bin '>= (rt-var 'u) (rt-u32 10))
          (rt-block
            (list
              (rt-local 'p2 'u32 (rt-bin '* (rt-var 'u) (rt-u32 2)))
              (rt-set! (rt-idx (rt-var 'tmp) (rt-var 'k))
                       (rt-idx (rt-var 'u_digits2) (rt-bin '+ (rt-var 'p2) (rt-u32 1))))
              (rt-stmt (rt-un 'pre++ (rt-var 'k)))
              (rt-set! (rt-idx (rt-var 'tmp) (rt-var 'k))
                       (rt-idx (rt-var 'u_digits2) (rt-var 'p2)))
              (rt-stmt (rt-un 'pre++ (rt-var 'k)))))
          (rt-block
            (list
              (rt-set! (rt-idx (rt-var 'tmp) (rt-var 'k))
                       (rt-cast 'i8 (rt-bin '+ (rt-ch #\0) (rt-cast 'i32 (rt-var 'u)))))
              (rt-stmt (rt-un 'pre++ (rt-var 'k))))))
        (rt-ret (rt-var 'k))))

    ;; Static non-variadic fast signed 64-bit snprintf("%d"/"%ld"/"%lld", sv)
    (rt-fn '(static) 'u_fmt_i64_snprintf 'i32 '((s . (ptr i8)) (n . u64) (sv . i64)) #f
      (list
        (rt-local 'tmp '(arr i8 24) #f)
        (rt-local 'neg 'i32 (rt-i 0))
        (rt-local 'uv 'u64 (rt-u64 0))
        (rt-if-else (rt-bin '< (rt-var 'sv) (rt-i 0))
          (rt-block
            (list
              (rt-set! (rt-var 'neg) (rt-i 1))
              (rt-set! (rt-var 'uv) (rt-bin '- (rt-u64 0) (rt-cast 'u64 (rt-var 'sv))))))
          (rt-set! (rt-var 'uv) (rt-cast 'u64 (rt-var 'sv))))
        (rt-local 'k 'i32 (rt-i 0))
        (%rt-emit-u64-to-tmp (rt-var 'uv) 'tmp 'k)
        (rt-local 'total 'i32 (rt-bin '+ (rt-var 'k) (rt-var 'neg)))
        (rt-if (rt-bin '== (rt-var 'n) (rt-u64 0))
          (rt-ret (rt-var 'total)))
        (rt-if (rt-bin '< (rt-cast 'u64 (rt-var 'total)) (rt-var 'n))
          (rt-block
            (list
              (rt-local 'pos 'u64 (rt-u64 0))
              (rt-if (rt-var 'neg)
                (rt-block
                  (list
                    (rt-set! (rt-idx (rt-var 's) (rt-u64 0)) (rt-ch #\-))
                    (rt-set! (rt-var 'pos) (rt-u64 1)))))
              (rt-while (rt-bin '> (rt-var 'k) (rt-i 0))
                (rt-block
                  (list
                    (rt-stmt (rt-un 'pre-- (rt-var 'k)))
                    (rt-set! (rt-idx (rt-var 's) (rt-var 'pos))
                             (rt-idx (rt-var 'tmp) (rt-var 'k)))
                    (rt-stmt (rt-un 'pre++ (rt-var 'pos))))))
              (rt-set! (rt-idx (rt-var 's) (rt-var 'pos)) (rt-i 0))
              (rt-ret (rt-var 'total)))))
        (rt-local 'pos2 'u64 (rt-u64 0))
        (rt-local 'lim 'u64 (rt-bin '- (rt-var 'n) (rt-u64 1)))
        (rt-if (rt-var 'neg)
          (rt-block
            (list
              (rt-if (rt-bin '< (rt-var 'pos2) (rt-var 'lim))
                     (rt-set! (rt-idx (rt-var 's) (rt-var 'pos2)) (rt-ch #\-)))
              (rt-stmt (rt-un 'pre++ (rt-var 'pos2))))))
        (rt-while (rt-bin '> (rt-var 'k) (rt-i 0))
          (rt-block
            (list
              (rt-stmt (rt-un 'pre-- (rt-var 'k)))
              (rt-if (rt-bin '< (rt-var 'pos2) (rt-var 'lim))
                     (rt-set! (rt-idx (rt-var 's) (rt-var 'pos2))
                              (rt-idx (rt-var 'tmp) (rt-var 'k))))
              (rt-stmt (rt-un 'pre++ (rt-var 'pos2))))))
        (rt-set! (rt-idx (rt-var 's) (rt-var 'lim)) (rt-i 0))
        (rt-ret (rt-var 'total))))

    ;; Fast-path snprintf(char *s, size_t n, const char *fmt, ...) -> int
    (rt-fn '() 'snprintf 'i32 '((s . (ptr i8)) (n . u64) (fmt . (ptr i8))) #t
      (list
        (rt-if (rt-bin '> (rt-var 'n) (rt-u64 2147483647))
               (rt-goto 'slow))
        ;; Single-specifier fast path for "%lld", "%ld", "%d"
        (rt-if (rt-bin '== (rt-deref (rt-var 'fmt)) (rt-ch #\%))
          (rt-block
            (list
              (rt-local 'f1 'i8 (rt-idx (rt-var 'fmt) (rt-i 1)))
              (rt-if (rt-bin 'land
                             (rt-bin '== (rt-var 'f1) (rt-ch #\d))
                             (rt-bin '== (rt-idx (rt-var 'fmt) (rt-i 2)) (rt-i 0)))
                (rt-block
                  (list
                    (rt-local 'ap_d 'va-list #f)
                    (rt-va-start 'ap_d 'fmt)
                    (rt-local 'svd 'i64 (rt-cast 'i64 (rt-va-arg 'ap_d 'i32)))
                    (rt-va-end 'ap_d)
                    (%rt-emit-inline-i64-snprintf 'svd 's 'n))))
              (rt-if (rt-bin '== (rt-var 'f1) (rt-ch #\l))
                (rt-block
                  (list
                    (rt-local 'f2 'i8 (rt-idx (rt-var 'fmt) (rt-i 2)))
                    (rt-if (rt-bin 'land
                                   (rt-bin '== (rt-var 'f2) (rt-ch #\d))
                                   (rt-bin '== (rt-idx (rt-var 'fmt) (rt-i 3)) (rt-i 0)))
                      (rt-block
                        (list
                          (rt-local 'ap_l 'va-list #f)
                          (rt-va-start 'ap_l 'fmt)
                          (rt-local 'svl 'i64 (rt-va-arg 'ap_l 'i64))
                          (rt-va-end 'ap_l)
                          (%rt-emit-inline-i64-snprintf 'svl 's 'n))))
                    (rt-if (rt-bin 'land
                                   (rt-bin '== (rt-var 'f2) (rt-ch #\l))
                                   (rt-bin 'land
                                           (rt-bin '== (rt-idx (rt-var 'fmt) (rt-i 3)) (rt-ch #\d))
                                           (rt-bin '== (rt-idx (rt-var 'fmt) (rt-i 4)) (rt-i 0))))
                      (rt-block
                        (list
                          (rt-local 'ap_ll 'va-list #f)
                          (rt-va-start 'ap_ll 'fmt)
                          (rt-local 'svll 'i64 (rt-va-arg 'ap_ll 'i64))
                          (rt-va-end 'ap_ll)
                          (%rt-emit-inline-i64-snprintf 'svll 's 'n))))))))))
        ;; Pass 1: validate format string supports direct fast formatting
        (rt-local 'p '(ptr i8) (rt-var 'fmt))
        (rt-while (rt-deref (rt-var 'p))
          (rt-block
            (list
              (rt-if (rt-bin '!= (rt-deref (rt-var 'p)) (rt-ch #\%))
                (rt-block
                  (list
                    (rt-stmt (rt-un 'pre++ (rt-var 'p)))
                    (rt-continue))))
              (rt-stmt (rt-un 'pre++ (rt-var 'p)))
              (rt-local 'zpad 'i32 (rt-i 0))
              (rt-local 'w 'i32 (rt-i 0))
              (rt-if (rt-bin '== (rt-deref (rt-var 'p)) (rt-ch #\0))
                (rt-block
                  (list
                    (rt-set! (rt-var 'zpad) (rt-i 1))
                    (rt-stmt (rt-un 'pre++ (rt-var 'p))))))
              (rt-while (rt-bin 'land
                                (rt-bin '>= (rt-deref (rt-var 'p)) (rt-ch #\0))
                                (rt-bin '<= (rt-deref (rt-var 'p)) (rt-ch #\9)))
                (rt-block
                  (list
                    (rt-if (rt-un 'lnot (rt-var 'zpad))
                           (rt-goto 'slow))
                    (rt-set! (rt-var 'w)
                             (rt-bin '+
                                     (rt-bin '* (rt-var 'w) (rt-i 10))
                                     (rt-bin '- (rt-deref (rt-var 'p)) (rt-ch #\0))))
                    (rt-if (rt-bin '> (rt-var 'w) (rt-i 64))
                           (rt-goto 'slow))
                    (rt-stmt (rt-un 'pre++ (rt-var 'p))))))
              (rt-local 'prec 'i32 (rt-i -1))
              (rt-if (rt-bin '== (rt-deref (rt-var 'p)) (rt-ch #\.))
                (rt-block
                  (list
                    (rt-if (rt-var 'zpad)
                           (rt-goto 'slow))
                    (rt-stmt (rt-un 'pre++ (rt-var 'p)))
                    (rt-if (rt-bin 'lor
                                   (rt-bin '< (rt-deref (rt-var 'p)) (rt-ch #\0))
                                   (rt-bin '> (rt-deref (rt-var 'p)) (rt-ch #\6)))
                           (rt-goto 'slow))
                    (rt-set! (rt-var 'prec) (rt-bin '- (rt-deref (rt-var 'p)) (rt-ch #\0)))
                    (rt-stmt (rt-un 'pre++ (rt-var 'p)))
                    (rt-if (rt-bin '!= (rt-deref (rt-var 'p)) (rt-ch #\f))
                           (rt-goto 'slow)))))
              (rt-local 'll 'i32 (rt-i 0))
              (rt-if (rt-bin '== (rt-deref (rt-var 'p)) (rt-ch #\l))
                (rt-block
                  (list
                    (rt-if (rt-bin '>= (rt-var 'prec) (rt-i 0))
                           (rt-goto 'slow))
                    (rt-set! (rt-var 'll) (rt-i 1))
                    (rt-stmt (rt-un 'pre++ (rt-var 'p)))
                    (rt-if (rt-bin '== (rt-deref (rt-var 'p)) (rt-ch #\l))
                      (rt-block
                        (list
                          (rt-set! (rt-var 'll) (rt-i 2))
                          (rt-stmt (rt-un 'pre++ (rt-var 'p)))))))))
              (rt-local 'sp 'i8 (rt-deref (rt-var 'p)))
              (rt-if (rt-bin 'lor
                             (rt-bin 'lor (rt-bin '== (rt-var 'sp) (rt-ch #\d))
                                     (rt-bin '== (rt-var 'sp) (rt-ch #\u)))
                             (rt-bin 'lor
                                     (rt-bin 'land (rt-bin '>= (rt-var 'prec) (rt-i 0))
                                             (rt-bin '== (rt-var 'sp) (rt-ch #\f)))
                                     (rt-bin 'land
                                             (rt-bin 'land (rt-bin '== (rt-var 'll) (rt-i 0))
                                                     (rt-un 'lnot (rt-var 'zpad)))
                                             (rt-bin 'lor
                                                     (rt-bin 'lor (rt-bin '== (rt-var 'sp) (rt-ch #\s))
                                                             (rt-bin '== (rt-var 'sp) (rt-ch #\c)))
                                                     (rt-bin '== (rt-var 'sp) (rt-ch #\%))))))
                (rt-block
                  (list
                    (rt-stmt (rt-un 'pre++ (rt-var 'p)))
                    (rt-continue))))
              (rt-goto 'slow))))

        ;; Pass 2: fast formatting with zero FILE allocation
        (rt-local 'ap 'va-list #f)
        (rt-va-start 'ap 'fmt)
        (rt-local 'pos 'u64 (rt-u64 0))
        (rt-local 'lim 'u64
                  (rt-tern (rt-bin '!= (rt-var 'n) (rt-u64 0))
                           (rt-bin '- (rt-var 'n) (rt-u64 1))
                           (rt-u64 0)))
        (rt-set! (rt-var 'p) (rt-var 'fmt))
        (rt-while (rt-deref (rt-var 'p))
          (rt-block
            (list
              (rt-if (rt-bin '!= (rt-deref (rt-var 'p)) (rt-ch #\%))
                (rt-block
                  (list
                    (rt-if (rt-bin '< (rt-var 'pos) (rt-var 'lim))
                           (rt-set! (rt-idx (rt-var 's) (rt-var 'pos)) (rt-deref (rt-var 'p))))
                    (rt-stmt (rt-un 'pre++ (rt-var 'pos)))
                    (rt-stmt (rt-un 'pre++ (rt-var 'p)))
                    (rt-continue))))
              (rt-stmt (rt-un 'pre++ (rt-var 'p)))
              (rt-local 'w 'i32 (rt-i 0))
              (rt-if (rt-bin '== (rt-deref (rt-var 'p)) (rt-ch #\0))
                (rt-block
                  (list
                    (rt-stmt (rt-un 'pre++ (rt-var 'p)))
                    (%rt-read-width-var 'p 'w))))
              (rt-local 'prec 'i32 (rt-i -1))
              (rt-if (rt-bin '== (rt-deref (rt-var 'p)) (rt-ch #\.))
                (rt-block
                  (list
                    (rt-stmt (rt-un 'pre++ (rt-var 'p)))
                    (rt-set! (rt-var 'prec) (rt-bin '- (rt-deref (rt-var 'p)) (rt-ch #\0)))
                    (rt-stmt (rt-un 'pre++ (rt-var 'p))))))
              (rt-local 'll 'i32 (rt-i 0))
              (rt-if (rt-bin '== (rt-deref (rt-var 'p)) (rt-ch #\l))
                (rt-block
                  (list
                    (rt-set! (rt-var 'll) (rt-i 1))
                    (rt-stmt (rt-un 'pre++ (rt-var 'p)))
                    (rt-if (rt-bin '== (rt-deref (rt-var 'p)) (rt-ch #\l))
                      (rt-block
                        (list
                          (rt-set! (rt-var 'll) (rt-i 2))
                          (rt-stmt (rt-un 'pre++ (rt-var 'p)))))))))
              (rt-local 'sp 'i8 (rt-deref (rt-var 'p)))
              (rt-if-else (rt-bin '== (rt-var 'sp) (rt-ch #\%))
                (rt-block
                  (list
                    (rt-if (rt-bin '< (rt-var 'pos) (rt-var 'lim))
                           (rt-set! (rt-idx (rt-var 's) (rt-var 'pos)) (rt-ch #\%)))
                    (rt-stmt (rt-un 'pre++ (rt-var 'pos)))))
                (rt-if-else (rt-bin '== (rt-var 'sp) (rt-ch #\c))
                  (rt-block
                    (list
                      (rt-local 'ch 'i32 (rt-va-arg 'ap 'i32))
                      (rt-if (rt-bin '< (rt-var 'pos) (rt-var 'lim))
                             (rt-set! (rt-idx (rt-var 's) (rt-var 'pos))
                                      (rt-cast 'i8 (rt-var 'ch))))
                      (rt-stmt (rt-un 'pre++ (rt-var 'pos)))))
                  (rt-if-else (rt-bin '== (rt-var 'sp) (rt-ch #\s))
                    (rt-block
                      (list
                        (rt-local 'str '(ptr i8) (rt-va-arg 'ap '(ptr i8)))
                        (rt-if (rt-un 'lnot (rt-var 'str))
                               (rt-set! (rt-var 'str) (rt-str "(null)")))
                        (rt-while (rt-deref (rt-var 'str))
                          (rt-block
                            (list
                              (rt-if (rt-bin '< (rt-var 'pos) (rt-var 'lim))
                                     (rt-set! (rt-idx (rt-var 's) (rt-var 'pos))
                                              (rt-deref (rt-var 'str))))
                              (rt-stmt (rt-un 'pre++ (rt-var 'pos)))
                              (rt-stmt (rt-un 'pre++ (rt-var 'str))))))))
                    (rt-if-else (rt-bin '== (rt-var 'sp) (rt-ch #\f))
                      (rt-block
                        (list
                          (rt-local 'dv 'f64 (rt-va-arg 'ap 'f64))
                          (rt-if (rt-bin 'lor
                                         (rt-bin '!= (rt-var 'dv) (rt-var 'dv))
                                         (rt-bin 'lor
                                                 (rt-bin '>= (rt-var 'dv) (rt-f64 "1.0e12"))
                                                 (rt-bin '<= (rt-var 'dv) (rt-un 'neg (rt-f64 "1.0e12")))))
                            (rt-block
                              (list
                                (rt-va-end 'ap)
                                (rt-goto 'slow))))
                          (rt-local 'fneg 'i32 (rt-i 0))
                          (rt-local 'av 'f64 (rt-var 'dv))
                          (rt-if-else (rt-bin '< (rt-var 'dv) (rt-f64 "0.0"))
                            (rt-block
                              (list
                                (rt-set! (rt-var 'fneg) (rt-i 1))
                                (rt-set! (rt-var 'av) (rt-bin '- (rt-f64 "0.0") (rt-var 'dv)))))
                            (rt-if (rt-bin 'land
                                           (rt-bin '== (rt-var 'dv) (rt-f64 "0.0"))
                                           (rt-bin '< (rt-bin '/ (rt-f64 "1.0") (rt-var 'dv)) (rt-f64 "0.0")))
                              (rt-block
                                (list
                                  (rt-va-end 'ap)
                                  (rt-goto 'slow)))))
                          (rt-local 'scaled 'f64
                                    (rt-bin '* (rt-var 'av) (rt-idx (rt-var 'u_pow10_d) (rt-var 'prec))))
                          (rt-local 'iv 'u64 (rt-cast 'u64 (rt-var 'scaled)))
                          (rt-local 'rem 'f64
                                    (rt-bin '- (rt-var 'scaled) (rt-cast 'f64 (rt-var 'iv))))
                          (rt-if (rt-bin 'land
                                         (rt-bin '> (rt-var 'rem) (rt-f64 "0.499999"))
                                         (rt-bin '< (rt-var 'rem) (rt-f64 "0.500001")))
                            (rt-block
                              (list
                                (rt-va-end 'ap)
                                (rt-goto 'slow))))
                          (rt-if (rt-bin '>= (rt-var 'rem) (rt-f64 "0.5"))
                                 (rt-stmt (rt-un 'pre++ (rt-var 'iv))))
                          (rt-local 'ipart 'u64 (rt-var 'iv))
                          (rt-local 'fpart 'u64 (rt-u64 0))
                          (rt-if (rt-bin '> (rt-var 'prec) (rt-i 0))
                            (rt-block
                              (list
                                (rt-local 'p10 'u64 (rt-idx (rt-var 'u_pow10_u) (rt-var 'prec)))
                                (rt-set! (rt-var 'ipart) (rt-bin '/ (rt-var 'iv) (rt-var 'p10)))
                                (rt-set! (rt-var 'fpart)
                                         (rt-bin '- (rt-var 'iv)
                                                 (rt-bin '* (rt-var 'ipart) (rt-var 'p10)))))))
                          (rt-if (rt-var 'fneg)
                            (rt-block
                              (list
                                (rt-if (rt-bin '< (rt-var 'pos) (rt-var 'lim))
                                       (rt-set! (rt-idx (rt-var 's) (rt-var 'pos)) (rt-ch #\-)))
                                (rt-stmt (rt-un 'pre++ (rt-var 'pos))))))
                          (rt-local 'itmp '(arr i8 24) #f)
                          (rt-local 'ik 'i32 (rt-i 0))
                          (%rt-emit-u64-to-tmp (rt-var 'ipart) 'itmp 'ik)
                          (rt-while (rt-bin '> (rt-var 'ik) (rt-i 0))
                            (rt-block
                              (list
                                (rt-stmt (rt-un 'pre-- (rt-var 'ik)))
                                (rt-if (rt-bin '< (rt-var 'pos) (rt-var 'lim))
                                       (rt-set! (rt-idx (rt-var 's) (rt-var 'pos))
                                                (rt-idx (rt-var 'itmp) (rt-var 'ik))))
                                (rt-stmt (rt-un 'pre++ (rt-var 'pos))))))
                          (rt-if (rt-bin '> (rt-var 'prec) (rt-i 0))
                            (rt-block
                              (list
                                (rt-if (rt-bin '< (rt-var 'pos) (rt-var 'lim))
                                       (rt-set! (rt-idx (rt-var 's) (rt-var 'pos)) (rt-ch #\.)))
                                (rt-stmt (rt-un 'pre++ (rt-var 'pos)))
                                (rt-local 'ftmp '(arr i8 8) #f)
                                (rt-local 'fk 'i32 (rt-i 0))
                                (rt-while (rt-bin '< (rt-var 'fk) (rt-var 'prec))
                                  (rt-block
                                    (list
                                      (rt-local 'fq 'u64 (rt-bin '/ (rt-var 'fpart) (rt-u64 10)))
                                      (rt-local 'fd 'i32
                                                (rt-cast 'i32
                                                         (rt-bin '- (rt-var 'fpart)
                                                                 (rt-bin '* (rt-var 'fq) (rt-u64 10)))))
                                      (rt-set! (rt-idx (rt-var 'ftmp) (rt-var 'fk))
                                               (rt-cast 'i8 (rt-bin '+ (rt-ch #\0) (rt-var 'fd))))
                                      (rt-stmt (rt-un 'pre++ (rt-var 'fk)))
                                      (rt-set! (rt-var 'fpart) (rt-var 'fq)))))
                                (rt-while (rt-bin '> (rt-var 'fk) (rt-i 0))
                                  (rt-block
                                    (list
                                      (rt-stmt (rt-un 'pre-- (rt-var 'fk)))
                                      (rt-if (rt-bin '< (rt-var 'pos) (rt-var 'lim))
                                             (rt-set! (rt-idx (rt-var 's) (rt-var 'pos))
                                                      (rt-idx (rt-var 'ftmp) (rt-var 'fk))))
                                      (rt-stmt (rt-un 'pre++ (rt-var 'pos)))))))))))
                      (rt-block
                        (list
                          (rt-local 'tmp '(arr i8 24) #f)
                          (rt-local 'neg 'i32 (rt-i 0))
                          (rt-local 'uv 'u64 (rt-u64 0))
                          (rt-if-else (rt-bin '== (rt-var 'sp) (rt-ch #\d))
                            (rt-block
                              (list
                                (rt-local 'sv 'i64
                                          (rt-tern (rt-bin '== (rt-var 'll) (rt-i 0))
                                                   (rt-cast 'i64 (rt-va-arg 'ap 'i32))
                                                   (rt-va-arg 'ap 'i64)))
                                (rt-if-else (rt-bin '< (rt-var 'sv) (rt-i 0))
                                  (rt-block
                                    (list
                                      (rt-set! (rt-var 'neg) (rt-i 1))
                                      (rt-set! (rt-var 'uv)
                                               (rt-bin '- (rt-u64 0) (rt-cast 'u64 (rt-var 'sv))))))
                                  (rt-set! (rt-var 'uv) (rt-cast 'u64 (rt-var 'sv))))))
                            (rt-set! (rt-var 'uv)
                                     (rt-tern (rt-bin '== (rt-var 'll) (rt-i 0))
                                              (rt-cast 'u64 (rt-va-arg 'ap 'u32))
                                              (rt-va-arg 'ap 'u64))))
                          (rt-local 'k 'i32 (rt-i 0))
                          (%rt-emit-u64-to-tmp (rt-var 'uv) 'tmp 'k)
                          (rt-if (rt-var 'neg)
                            (rt-block
                              (list
                                (rt-if (rt-bin '< (rt-var 'pos) (rt-var 'lim))
                                       (rt-set! (rt-idx (rt-var 's) (rt-var 'pos)) (rt-ch #\-)))
                                (rt-stmt (rt-un 'pre++ (rt-var 'pos))))))
                          (rt-local 'zeros 'i32 (rt-bin '- (rt-bin '- (rt-var 'w) (rt-var 'k)) (rt-var 'neg)))
                          (rt-while (rt-bin '> (rt-var 'zeros) (rt-i 0))
                            (rt-block
                              (list
                                (rt-if (rt-bin '< (rt-var 'pos) (rt-var 'lim))
                                       (rt-set! (rt-idx (rt-var 's) (rt-var 'pos)) (rt-ch #\0)))
                                (rt-stmt (rt-un 'pre++ (rt-var 'pos)))
                                (rt-stmt (rt-un 'pre-- (rt-var 'zeros))))))
                          (rt-while (rt-bin '> (rt-var 'k) (rt-i 0))
                            (rt-block
                              (list
                                (rt-stmt (rt-un 'pre-- (rt-var 'k)))
                                (rt-if (rt-bin '< (rt-var 'pos) (rt-var 'lim))
                                       (rt-set! (rt-idx (rt-var 's) (rt-var 'pos))
                                                (rt-idx (rt-var 'tmp) (rt-var 'k))))
                                (rt-stmt (rt-un 'pre++ (rt-var 'pos))))))))))))
              (rt-stmt (rt-un 'pre++ (rt-var 'p))))))
        (rt-if (rt-bin 'land (rt-bin '!= (rt-var 'n) (rt-u64 0)) (rt-var 's))
          (rt-set! (rt-idx (rt-var 's)
                           (rt-tern (rt-bin '< (rt-var 'pos) (rt-var 'n))
                                    (rt-var 'pos)
                                    (rt-bin '- (rt-var 'n) (rt-u64 1))))
                   (rt-i 0)))
        (rt-va-end 'ap)
        (rt-ret (rt-cast 'i32 (rt-var 'pos)))

        (rt-label 'slow
          (rt-block
            (list
              (rt-local 'ap2 'va-list #f)
              (rt-va-start 'ap2 'fmt)
              (rt-local 'rv 'i32 (rt-call 'vsnprintf
                                          (list (rt-var 's) (rt-var 'n)
                                                (rt-var 'fmt) (rt-var 'ap2))))
              (rt-va-end 'ap2)
              (rt-ret (rt-var 'rv)))))))

      ;; -----------------------------------------------------------------
      ;; Exact IEEE-754 double floor(x) and ceil(x) (0 pushes, branch-fast)
      ;; -----------------------------------------------------------------
      (rt-fn '() 'floor 'f64 '((x . f64)) #f
        (list
          (rt-local 'u 'u64 (rt-deref (rt-cast '(ptr u64) (rt-addr (rt-var 'x)))))
          (rt-local 'e 'i64
                    (rt-bin '- (rt-cast 'i64
                                        (rt-bin 'bit-and
                                                (rt-bin '>> (rt-var 'u) (rt-i 52))
                                                (rt-u64-s "0x7ffULL")))
                            (rt-i 1023)))
          (rt-if (rt-bin '>= (rt-var 'e) (rt-i 52))
            (rt-ret (rt-var 'x)))
          (rt-if (rt-bin '< (rt-var 'e) (rt-i 0))
            (rt-block
              (list
                (rt-if (rt-bin '== (rt-bin '<< (rt-var 'u) (rt-i 1)) (rt-u64 0))
                  (rt-ret (rt-var 'x)))
                (rt-if (rt-bin '!= (rt-bin '>> (rt-var 'u) (rt-i 63)) (rt-u64 0))
                  (rt-ret (rt-un 'neg (rt-f64 "1.0"))))
                (rt-ret (rt-f64 "0.0")))))
          (rt-local 'mask 'u64
                    (rt-bin '- (rt-bin '<< (rt-u64 1) (rt-bin '- (rt-i 52) (rt-var 'e)))
                            (rt-u64 1)))
          (rt-if (rt-bin '== (rt-bin 'bit-and (rt-var 'u) (rt-var 'mask)) (rt-u64 0))
            (rt-ret (rt-var 'x)))
          (rt-if (rt-bin '!= (rt-bin '>> (rt-var 'u) (rt-i 63)) (rt-u64 0))
            (rt-stmt (rt-asg '+= (rt-var 'u) (rt-bin '+ (rt-var 'mask) (rt-u64 1)))))
          (rt-stmt (rt-asg 'bit-and= (rt-var 'u) (rt-un 'bit-not (rt-var 'mask))))
          (rt-local 'res_u 'u64 (rt-var 'u))
          (rt-ret (rt-deref (rt-cast '(ptr f64) (rt-addr (rt-var 'res_u)))))))

      (rt-fn '() 'ceil 'f64 '((x . f64)) #f
        (list
          (rt-local 'u 'u64 (rt-deref (rt-cast '(ptr u64) (rt-addr (rt-var 'x)))))
          (rt-local 'e 'i64
                    (rt-bin '- (rt-cast 'i64
                                        (rt-bin 'bit-and
                                                (rt-bin '>> (rt-var 'u) (rt-i 52))
                                                (rt-u64-s "0x7ffULL")))
                            (rt-i 1023)))
          (rt-if (rt-bin '>= (rt-var 'e) (rt-i 52))
            (rt-ret (rt-var 'x)))
          (rt-if (rt-bin '< (rt-var 'e) (rt-i 0))
            (rt-block
              (list
                (rt-if (rt-bin '== (rt-bin '<< (rt-var 'u) (rt-i 1)) (rt-u64 0))
                  (rt-ret (rt-var 'x)))
                (rt-if (rt-bin '!= (rt-bin '>> (rt-var 'u) (rt-i 63)) (rt-u64 0))
                  (rt-block
                    (list
                      (rt-local 'negz 'u64 (rt-u64-s "0x8000000000000000ULL"))
                      (rt-ret (rt-deref (rt-cast '(ptr f64) (rt-addr (rt-var 'negz))))))))
                (rt-ret (rt-f64 "1.0")))))
          (rt-local 'mask 'u64
                    (rt-bin '- (rt-bin '<< (rt-u64 1) (rt-bin '- (rt-i 52) (rt-var 'e)))
                            (rt-u64 1)))
          (rt-if (rt-bin '== (rt-bin 'bit-and (rt-var 'u) (rt-var 'mask)) (rt-u64 0))
            (rt-ret (rt-var 'x)))
          (rt-if (rt-bin '== (rt-bin '>> (rt-var 'u) (rt-i 63)) (rt-u64 0))
            (rt-stmt (rt-asg '+= (rt-var 'u) (rt-bin '+ (rt-var 'mask) (rt-u64 1)))))
          (rt-stmt (rt-asg 'bit-and= (rt-var 'u) (rt-un 'bit-not (rt-var 'mask))))
          (rt-local 'res_u 'u64 (rt-var 'u))
          (rt-ret (rt-deref (rt-cast '(ptr f64) (rt-addr (rt-var 'res_u)))))))

      ;; -----------------------------------------------------------------
      ;; Exact IEEE-754 double fmod(x, y) with fast |y| == 1.0 path
      ;; -----------------------------------------------------------------
      (rt-fn '() 'fmod 'f64 '((x . f64) (y . f64)) #f
        (list
          (rt-local 'uxi 'u64 (rt-deref (rt-cast '(ptr u64) (rt-addr (rt-var 'x)))))
          (rt-local 'uyi 'u64 (rt-deref (rt-cast '(ptr u64) (rt-addr (rt-var 'y)))))
          (rt-local 'abs_uy 'u64 (rt-bin 'bit-and (rt-var 'uyi) (rt-u64-s "0x7fffffffffffffffULL")))
          (rt-local 'abs_ux 'u64 (rt-bin 'bit-and (rt-var 'uxi) (rt-u64-s "0x7fffffffffffffffULL")))
          ;; Fast path when |y| == 1.0 (e.g. Lua math x % 1)
          (rt-if (rt-bin '== (rt-var 'abs_uy) (rt-u64-s "0x3ff0000000000000ULL"))
            (rt-block
              (list
                (rt-if (rt-bin '< (rt-var 'abs_ux) (rt-u64-s "0x3ff0000000000000ULL"))
                  (rt-ret (rt-var 'x)))
                (rt-if (rt-bin '< (rt-var 'abs_ux) (rt-u64-s "0x4330000000000000ULL"))
                  (rt-block
                    (list
                      (rt-local 'r 'f64
                                (rt-bin '- (rt-var 'x)
                                        (rt-cast 'f64 (rt-cast 'i64 (rt-var 'x)))))
                      (rt-if (rt-bin '!= (rt-var 'r) (rt-f64 "0.0"))
                        (rt-ret (rt-var 'r)))
                      (rt-local 'z0 'u64 (rt-bin 'bit-and (rt-var 'uxi) (rt-u64-s "0x8000000000000000ULL")))
                      (rt-ret (rt-deref (rt-cast '(ptr f64) (rt-addr (rt-var 'z0))))))))
                (rt-if (rt-bin '< (rt-var 'abs_ux) (rt-u64-s "0x7ff0000000000000ULL"))
                  (rt-block
                    (list
                      (rt-local 'z1 'u64 (rt-bin 'bit-and (rt-var 'uxi) (rt-u64-s "0x8000000000000000ULL")))
                      (rt-ret (rt-deref (rt-cast '(ptr f64) (rt-addr (rt-var 'z1)))))))))))
          ;; General IEEE-754 fmod algorithm
          (rt-local 'ex 'i32
                    (rt-cast 'i32 (rt-bin 'bit-and (rt-bin '>> (rt-var 'uxi) (rt-i 52)) (rt-u64-s "0x7ffULL"))))
          (rt-local 'ey 'i32
                    (rt-cast 'i32 (rt-bin 'bit-and (rt-bin '>> (rt-var 'uyi) (rt-i 52)) (rt-u64-s "0x7ffULL"))))
          (rt-local 'sx 'i32
                    (rt-cast 'i32 (rt-bin '>> (rt-var 'uxi) (rt-i 63))))
          (rt-if (rt-bin 'lor
                         (rt-bin 'lor
                                 (rt-bin '== (rt-var 'abs_uy) (rt-u64 0))
                                 (rt-bin '> (rt-var 'abs_uy) (rt-u64-s "0x7ff0000000000000ULL")))
                         (rt-bin '== (rt-var 'ex) (rt-i #x7ff)))
            (rt-ret (rt-bin '/ (rt-bin '* (rt-var 'x) (rt-var 'y))
                            (rt-bin '* (rt-var 'x) (rt-var 'y)))))
          (rt-if (rt-bin '<= (rt-var 'abs_ux) (rt-var 'abs_uy))
            (rt-block
              (list
                (rt-if (rt-bin '== (rt-var 'abs_ux) (rt-var 'abs_uy))
                  (rt-ret (rt-bin '* (rt-f64 "0.0") (rt-var 'x))))
                (rt-ret (rt-var 'x)))))
          (rt-local 'i 'u64 (rt-u64 0))
          (rt-if-else (rt-bin '== (rt-var 'ex) (rt-i 0))
            (rt-block
              (list
                (rt-set! (rt-var 'i) (rt-bin '<< (rt-var 'uxi) (rt-i 12)))
                (rt-while (rt-bin '== (rt-bin '>> (rt-var 'i) (rt-i 63)) (rt-u64 0))
                  (rt-block
                    (list
                      (rt-stmt (rt-un 'pre-- (rt-var 'ex)))
                      (rt-stmt (rt-asg '<<= (rt-var 'i) (rt-i 1))))))
                (rt-stmt (rt-asg '<<= (rt-var 'uxi) (rt-bin '- (rt-i 1) (rt-var 'ex))))))
            (rt-block
              (list
                (rt-stmt (rt-asg 'bit-and= (rt-var 'uxi) (rt-u64-s "0x000fffffffffffffULL")))
                (rt-stmt (rt-asg 'bit-or= (rt-var 'uxi) (rt-u64-s "0x0010000000000000ULL"))))))
          (rt-if-else (rt-bin '== (rt-var 'ey) (rt-i 0))
            (rt-block
              (list
                (rt-set! (rt-var 'i) (rt-bin '<< (rt-var 'uyi) (rt-i 12)))
                (rt-while (rt-bin '== (rt-bin '>> (rt-var 'i) (rt-i 63)) (rt-u64 0))
                  (rt-block
                    (list
                      (rt-stmt (rt-un 'pre-- (rt-var 'ey)))
                      (rt-stmt (rt-asg '<<= (rt-var 'i) (rt-i 1))))))
                (rt-stmt (rt-asg '<<= (rt-var 'uyi) (rt-bin '- (rt-i 1) (rt-var 'ey))))))
            (rt-block
              (list
                (rt-stmt (rt-asg 'bit-and= (rt-var 'uyi) (rt-u64-s "0x000fffffffffffffULL")))
                (rt-stmt (rt-asg 'bit-or= (rt-var 'uyi) (rt-u64-s "0x0010000000000000ULL"))))))
          (rt-while (rt-bin '> (rt-var 'ex) (rt-var 'ey))
            (rt-block
              (list
                (rt-set! (rt-var 'i) (rt-bin '- (rt-var 'uxi) (rt-var 'uyi)))
                (rt-if (rt-bin '== (rt-bin '>> (rt-var 'i) (rt-i 63)) (rt-u64 0))
                  (rt-block
                    (list
                      (rt-if (rt-bin '== (rt-var 'i) (rt-u64 0))
                        (rt-ret (rt-bin '* (rt-f64 "0.0") (rt-var 'x))))
                      (rt-set! (rt-var 'uxi) (rt-var 'i)))))
                (rt-stmt (rt-asg '<<= (rt-var 'uxi) (rt-i 1)))
                (rt-stmt (rt-un 'pre-- (rt-var 'ex))))))
          (rt-set! (rt-var 'i) (rt-bin '- (rt-var 'uxi) (rt-var 'uyi)))
          (rt-if (rt-bin '== (rt-bin '>> (rt-var 'i) (rt-i 63)) (rt-u64 0))
            (rt-block
              (list
                (rt-if (rt-bin '== (rt-var 'i) (rt-u64 0))
                  (rt-ret (rt-bin '* (rt-f64 "0.0") (rt-var 'x))))
                (rt-set! (rt-var 'uxi) (rt-var 'i)))))
          (rt-while (rt-bin '== (rt-bin '>> (rt-var 'uxi) (rt-i 52)) (rt-u64 0))
            (rt-block
              (list
                (rt-stmt (rt-asg '<<= (rt-var 'uxi) (rt-i 1)))
                (rt-stmt (rt-un 'pre-- (rt-var 'ex))))))
          (rt-if-else (rt-bin '> (rt-var 'ex) (rt-i 0))
            (rt-block
              (list
                (rt-stmt (rt-asg '-= (rt-var 'uxi) (rt-u64-s "0x0010000000000000ULL")))
                (rt-stmt (rt-asg 'bit-or= (rt-var 'uxi) (rt-bin '<< (rt-cast 'u64 (rt-var 'ex)) (rt-i 52))))))
            (rt-stmt (rt-asg '>>= (rt-var 'uxi) (rt-bin '- (rt-i 1) (rt-var 'ex)))))
          (rt-stmt (rt-asg 'bit-or= (rt-var 'uxi) (rt-bin '<< (rt-cast 'u64 (rt-var 'sx)) (rt-i 63))))
          (rt-ret (rt-deref (rt-cast '(ptr f64) (rt-addr (rt-var 'uxi)))))))))
