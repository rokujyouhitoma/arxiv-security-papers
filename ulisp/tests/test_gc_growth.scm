;;; =======================================================================
;;; ULisp Test Suite: Generational GC Dynamic Heap Growth Policy & mremap (Issue #566)
;;; =======================================================================

(test-begin "gc-growth")

(define-syntax assert-true
  (syntax-rules ()
    ((assert-true val msg)
     (test-assert msg val))))

(define-syntax assert-equal
  (syntax-rules ()
    ((assert-equal actual expected msg)
     (test-equal msg expected actual))))

(flush-output-port)

;; 1. Initialize Generational GC with 256KB Nursery and 64KB Initial Mature Space (1MB VMA reserved)
(let* ((nursery-size 262144)
       (initial-mature-size 65536)
       (max-mature-size 1048576)
       (total-reserved (+ nursery-size (+ (* max-mature-size 2) 32768)))
       (heap-ptr (sys-mmap total-reserved))
       (nursery-base heap-ptr)
       (mature-from (%ptr-add nursery-base nursery-size))
       (mature-to (%ptr-add mature-from max-mature-size))
       (remset-ptr (%ptr-add mature-to max-mature-size)))
  (gc-init-generational! nursery-base nursery-size mature-from mature-to initial-mature-size (%get-rsp) remset-ptr)
  (set-gc-max-size! max-mature-size)

  ;; Verify initial state
  (assert-equal (gc-growth-count) 0 "Initial growth count is 0")
  (assert-equal (gc-mature-size) initial-mature-size "Initial mature size matches configuration")

  ;; 2. Allocate and promote small objects
  (let ((obj1 (cons 100 200))
        (obj2 (vector 1 2 3 4 5)))
    (gc-minor-collect! (%get-rsp))
    (assert-equal (car obj1) 100 "Promoted pair car preserved")
    (assert-equal (cdr obj1) 200 "Promoted pair cdr preserved")
    (assert-equal (vector-ref obj2 2) 3 "Promoted vector element preserved")

    ;; 3. Allocate a list of 2200 pairs (2200 * 24 = 52800 bytes > 65536 * 0.7 = 45875 bytes)
    (let ((acc (let loop ((i 0) (lst '()))
                 (if (< i 2200)
                     (loop (+ i 1) (cons i lst))
                     lst))))
      ;; Force minor GC to promote all 2200 pairs into mature space
      (gc-minor-collect! (%get-rsp))
      (assert-true (> (gc-growth-count) 0) "Dynamic growth occurred when occupancy exceeded 70%")
      (assert-true (> (gc-mature-size) initial-mature-size) "Mature size expanded beyond initial size")
      (assert-equal (car acc) 2199 "Data head preserved after dynamic expansion")
      (assert-equal (car (cdr acc)) 2198 "Data tail preserved after dynamic expansion")

      ;; 4. Continue allocating to trigger a second growth cycle (3500 more pairs)
      (let ((acc2 (let loop2 ((j 0) (lst2 acc))
                    (if (< j 3500)
                        (loop2 (+ j 1) (cons j lst2))
                        lst2))))
        (gc-minor-collect! (%get-rsp))
        (assert-true (>= (gc-growth-count) 2) "Multi-cycle dynamic expansion succeeds (>= 2)")
        (assert-equal (car acc2) 3499 "Data integrity preserved across multiple expansions")
        #t))))

;; 5. Native Remset Overflow (> 4096 entries) & Full Mature Fallback Scan (Issue #998)
(let* ((nursery-size 2097152)
       (initial-mature-size 524288)
       (max-mature-size 2097152)
       (total-reserved (+ nursery-size (+ (* max-mature-size 2) 32768)))
       (heap-ptr (sys-mmap total-reserved))
       (nursery-base heap-ptr)
       (mature-from (%ptr-add nursery-base nursery-size))
       (mature-to (%ptr-add mature-from max-mature-size))
       (remset-ptr (%ptr-add mature-to max-mature-size)))
  (gc-init-generational! nursery-base nursery-size mature-from mature-to initial-mature-size (%get-rsp) remset-ptr)
  (set-gc-max-size! max-mature-size)

  (let ((alloc-trash
         (lambda (n)
           (let ((box (make-vector 1 #f)))
             (let loop ((i 0))
               (if (< i n)
                   (begin
                     (vector-set! box 0 (cons i '()))
                     (loop (+ i 1)))
                   (car (vector-ref box 0)))))))
        (v (make-vector 4500 #f)))
    (let init-v ((i 0))
      (if (< i 4500)
          (begin
            (vector-set! v i (cons 0 0))
            (init-v (+ i 1)))))
    ;; Promote v and 4500 pairs into mature space via native gc-reclaim-if-over!
    (alloc-trash 45000)
    (gc-reclaim-if-over! 1)
    ;; Mutate 4500 mature pairs with newly allocated nursery pairs (> 4096 remset limit)
    (let mut-v ((i 0))
      (if (< i 4500)
          (begin
            (set-car! (vector-ref v i) (cons i (+ i 10000)))
            (mut-v (+ i 1)))))
    ;; Trigger second native Minor GC; must scan full mature via remset overflow flag
    (alloc-trash 45000)
    (gc-reclaim-if-over! 1)
    (assert-equal (gc-minor-count) 2 "Two native Minor GCs executed via gc-reclaim-if-over!")
    (let ((ok (let chk ((i 0))
                (if (>= i 4500)
                    #t
                    (let ((cell (car (vector-ref v i))))
                      (if (and (pair? cell)
                               (= (car cell) i)
                               (= (cdr cell) (+ i 10000)))
                          (chk (+ i 1))
                          #f))))))
      (assert-true ok "All 4500 remset-overflow mutated mature pairs preserved across native Minor GC"))))

;; 6. Native Major GC Compaction & MADV_DONTNEED Recovery (Issue #998)
(let* ((nursery-size 2097152)
       (initial-mature-size 262144)
       (max-mature-size 1048576)
       (total-reserved (+ nursery-size (+ (* max-mature-size 2) 32768)))
       (heap-ptr (sys-mmap total-reserved))
       (nursery-base heap-ptr)
       (mature-from (%ptr-add nursery-base nursery-size))
       (mature-to (%ptr-add mature-from max-mature-size))
       (remset-ptr (%ptr-add mature-to max-mature-size)))
  (gc-init-generational! nursery-base nursery-size mature-from mature-to initial-mature-size (%get-rsp) remset-ptr)
  (set-gc-max-size! max-mature-size)

  (let ((alloc-trash
         (lambda (n)
           (let ((box (make-vector 1 #f)))
             (let loop ((i 0))
               (if (< i n)
                   (begin
                     (vector-set! box 0 (cons i '()))
                     (loop (+ i 1)))
                   (car (vector-ref box 0)))))))
        (anchor (cons 777 888)))
    (let round ((r 0))
      (if (< r 4)
          (let ((dead-list (let mk ((k 0) (acc '()))
                             (if (< k 4000)
                                 (mk (+ k 1) (cons k acc))
                                 acc))))
            ;; Keep dead-list alive across one native Minor GC so it promotes to mature
            (alloc-trash 45000)
            (gc-reclaim-if-over! 1)
            (if (= (car dead-list) 3999)
                (round (+ r 1))))))
    ;; One final native Minor GC after all dead-lists became unreachable -> Major GC triggers
    (alloc-trash 45000)
    (gc-reclaim-if-over! 1)
    (assert-true (> (gc-major-count) 0) "Native Major GC triggered after repeated mature promotions")
    (assert-equal (car anchor) 777 "Live anchor car preserved after native Major GC")
    (assert-equal (cdr anchor) 888 "Live anchor cdr preserved after native Major GC")))

(test-end "gc-growth")
