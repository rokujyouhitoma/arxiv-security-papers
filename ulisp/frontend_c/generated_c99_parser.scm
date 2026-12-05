;;; =======================================================================
;;; Auto-generated Direct-Style Static Scheme PEG Parser (Issue #948)
;;; Grammar: C99 | Prefix: c99ds- | Entry: translation_unit
;;; Zero CPS combinators, zero closure chains, zero local set!.
;;; =======================================================================

;;; Hoisted Character Class Predicates
(define *c99ds-cc-0* (make-char-class-pred "a-zA-Z_" #f))
(define *c99ds-cc-1* (make-char-class-pred "a-zA-Z0-9_" #f))
(define *c99ds-cc-2* (make-char-class-pred "0-9a-fA-F" #f))
(define *c99ds-cc-3* (make-char-class-pred "0-9" #f))
(define *c99ds-cc-4* (make-char-class-pred "0-7" #f))
(define *c99ds-cc-5* (make-char-class-pred "1-9" #f))
(define *c99ds-cc-6* (make-char-class-pred "'\\\\\\r\\n" #t))
(define *c99ds-cc-7* (make-char-class-pred "\"\\\\\\r\\n" #t))
(define *c99ds-cc-8* (make-char-class-pred " \\t\\r\\n" #f))
(define *c99ds-cc-9* (make-char-class-pred "\\r\\n" #t))

;;; Rule: translation_unit [memo]
(define (c99ds-translation_unit ctx env pos)
  (peg-ds:rule-memo ctx 'translation_unit pos
    (lambda ()
      (let ((rdec_10 (let ((sp_0 (c99ds-ws ctx env pos)))
      (if sp_0
          (let ((sv_1 (parse-ctx-res-val ctx)))
            (let ((sp_2 (let ((rp1_8 (c99ds-external_declaration ctx env sp_0)))
                      (if rp1_8
                          (let ((rv1_9 (parse-ctx-res-val ctx)))
                            (if (<= rp1_8 sp_0)
                                (begin (parse-ctx-res-val-set! ctx (list rv1_9)) rp1_8)
                                (let rloop_4 ((rcur_5 rp1_8) (racc_6 (list rv1_9)))
                                  (let ((rnext_7 (c99ds-external_declaration ctx env rcur_5)))
                                    (if (and rnext_7 (> rnext_7 rcur_5))
                                        (rloop_4 rnext_7 (cons (parse-ctx-res-val ctx) racc_6))
                                        (begin (parse-ctx-res-val-set! ctx (reverse racc_6)) rcur_5))))))
                          #f))))
                (if sp_2
                    (let ((sv_3 (parse-ctx-res-val ctx)))
                      (begin
                          (parse-ctx-res-val-set! ctx (list sv_1 sv_3))
                          sp_2))
                    #f)))
          #f))))
      (if rdec_10
          (c99ds-decorate-rule 'translation_unit ctx env pos rdec_10 (parse-ctx-res-val ctx))
          #f)))))

;;; Rule: external_declaration [memo]
(define (c99ds-external_declaration ctx env pos)
  (peg-ds:rule-memo ctx 'external_declaration pos
    (lambda ()
      (or
      (c99ds-top_asm_decl ctx env pos)
      (c99ds-function_definition ctx env pos)
      (c99ds-declaration ctx env pos)
      (c99ds-empty_external_decl ctx env pos)))))

;;; Rule: empty_external_decl [memo]
(define (c99ds-empty_external_decl ctx env pos)
  (peg-ds:rule-memo ctx 'empty_external_decl pos
    (lambda ()
      (let ((rdec_15 (let ((sp_11 (peg-ds:lit1 ctx pos #\; ";" "';'")))
      (if sp_11
          (let ((sv_12 (parse-ctx-res-val ctx)))
            (let ((sp_13 (c99ds-ws ctx env sp_11)))
                (if sp_13
                    (let ((sv_14 (parse-ctx-res-val ctx)))
                      (begin
                          (parse-ctx-res-val-set! ctx (list sv_12 sv_14))
                          sp_13))
                    #f)))
          #f))))
      (if rdec_15
          (c99ds-decorate-rule 'empty_external_decl ctx env pos rdec_15 (parse-ctx-res-val ctx))
          #f)))))

;;; Rule: top_asm_decl [memo]
(define (c99ds-top_asm_decl ctx env pos)
  (peg-ds:rule-memo ctx 'top_asm_decl pos
    (lambda ()
      (let ((rdec_37 (let ((sp_16 (or
            (peg-ds:lit ctx pos "__asm__" 7 #\_ "'__asm__'")
            (peg-ds:lit ctx pos "__asm" 5 #\_ "'__asm'")
            (peg-ds:lit ctx pos "asm" 3 #\a "'asm'"))))
      (if sp_16
          (let ((sv_17 (parse-ctx-res-val ctx)))
            (let ((sp_18 (let ((pred_20 (c99ds-ident_cont ctx env sp_16)))
                      (if pred_20
                          #f
                          (begin (parse-ctx-res-val-set! ctx #t) sp_16)))))
                (if sp_18
                    (let ((sv_19 (parse-ctx-res-val ctx)))
                      (let ((sp_21 (c99ds-ws ctx env sp_18)))
                          (if sp_21
                              (let ((sv_22 (parse-ctx-res-val ctx)))
                                (let ((sp_23 (peg-ds:lit1 ctx sp_21 #\( "(" "'('")))
                                    (if sp_23
                                        (let ((sv_24 (parse-ctx-res-val ctx)))
                                          (let ((sp_25 (c99ds-ws ctx env sp_23)))
                                              (if sp_25
                                                  (let ((sv_26 (parse-ctx-res-val ctx)))
                                                    (let ((sp_27 (c99ds-asm_template ctx env sp_25)))
                                                        (if sp_27
                                                            (let ((sv_28 (parse-ctx-res-val ctx)))
                                                              (let ((sp_29 (peg-ds:lit1 ctx sp_27 #\) ")" "')'")))
                                                                  (if sp_29
                                                                      (let ((sv_30 (parse-ctx-res-val ctx)))
                                                                        (let ((sp_31 (c99ds-ws ctx env sp_29)))
                                                                            (if sp_31
                                                                                (let ((sv_32 (parse-ctx-res-val ctx)))
                                                                                  (let ((sp_33 (peg-ds:lit1 ctx sp_31 #\; ";" "';'")))
                                                                                      (if sp_33
                                                                                          (let ((sv_34 (parse-ctx-res-val ctx)))
                                                                                            (let ((sp_35 (c99ds-ws ctx env sp_33)))
                                                                                                (if sp_35
                                                                                                    (let ((sv_36 (parse-ctx-res-val ctx)))
                                                                                                      (begin
                                                                                                          (parse-ctx-res-val-set! ctx (list sv_17 sv_19 sv_22 sv_24 sv_26 sv_28 sv_30 sv_32 sv_34 sv_36))
                                                                                                          sp_35))
                                                                                                    #f)))
                                                                                          #f)))
                                                                                #f)))
                                                                      #f)))
                                                            #f)))
                                                  #f)))
                                        #f)))
                              #f)))
                    #f)))
          #f))))
      (if rdec_37
          (c99ds-decorate-rule 'top_asm_decl ctx env pos rdec_37 (parse-ctx-res-val ctx))
          #f)))))

;;; Rule: function_definition [bare]
(define (c99ds-function_definition ctx env pos)
  (c99ds-override-function-definition ctx env pos))

;;; Rule: declaration_list [memo]
(define (c99ds-declaration_list ctx env pos)
  (peg-ds:rule-memo ctx 'declaration_list pos
    (lambda ()
      (let ((rp1_42 (c99ds-declaration ctx env pos)))
      (if rp1_42
          (let ((rv1_43 (parse-ctx-res-val ctx)))
            (if (<= rp1_42 pos)
                (begin (parse-ctx-res-val-set! ctx (list rv1_43)) rp1_42)
                (let rloop_38 ((rcur_39 rp1_42) (racc_40 (list rv1_43)))
                  (let ((rnext_41 (c99ds-declaration ctx env rcur_39)))
                    (if (and rnext_41 (> rnext_41 rcur_39))
                        (rloop_38 rnext_41 (cons (parse-ctx-res-val ctx) racc_40))
                        (begin (parse-ctx-res-val-set! ctx (reverse racc_40)) rcur_39))))))
          #f)))))

;;; Rule: declaration [memo]
(define (c99ds-declaration ctx env pos)
  (peg-ds:rule-memo ctx 'declaration pos
    (lambda ()
      (or
      (c99ds-explicit_declaration ctx env pos)
      (c99ds-typedef_declaration ctx env pos)))))

;;; Rule: explicit_declaration [memo]
(define (c99ds-explicit_declaration ctx env pos)
  (peg-ds:rule-memo ctx 'explicit_declaration pos
    (lambda ()
      (let ((rdec_53 (let ((sp_44 (c99ds-explicit_declaration_specifiers ctx env pos)))
      (if sp_44
          (let ((sv_45 (parse-ctx-res-val ctx)))
            (let ((sp_46 (let ((opt_48 (c99ds-init_declarator_list ctx env sp_44)))
                      (if opt_48
                          opt_48
                          (begin (parse-ctx-res-val-set! ctx #f) sp_44)))))
                (if sp_46
                    (let ((sv_47 (parse-ctx-res-val ctx)))
                      (let ((sp_49 (peg-ds:lit1 ctx sp_46 #\; ";" "';'")))
                          (if sp_49
                              (let ((sv_50 (parse-ctx-res-val ctx)))
                                (let ((sp_51 (c99ds-ws ctx env sp_49)))
                                    (if sp_51
                                        (let ((sv_52 (parse-ctx-res-val ctx)))
                                          (begin
                                              (parse-ctx-res-val-set! ctx (list sv_45 sv_47 sv_50 sv_52))
                                              sp_51))
                                        #f)))
                              #f)))
                    #f)))
          #f))))
      (if rdec_53
          (c99ds-decorate-rule 'explicit_declaration ctx env pos rdec_53 (parse-ctx-res-val ctx))
          #f)))))

;;; Rule: typedef_declaration [memo]
(define (c99ds-typedef_declaration ctx env pos)
  (peg-ds:rule-memo ctx 'typedef_declaration pos
    (lambda ()
      (let ((rdec_62 (let ((sp_54 (c99ds-typedef_declaration_specifiers ctx env pos)))
      (if sp_54
          (let ((sv_55 (parse-ctx-res-val ctx)))
            (let ((sp_56 (c99ds-typedef_init_declarator_list ctx env sp_54)))
                (if sp_56
                    (let ((sv_57 (parse-ctx-res-val ctx)))
                      (let ((sp_58 (peg-ds:lit1 ctx sp_56 #\; ";" "';'")))
                          (if sp_58
                              (let ((sv_59 (parse-ctx-res-val ctx)))
                                (let ((sp_60 (c99ds-ws ctx env sp_58)))
                                    (if sp_60
                                        (let ((sv_61 (parse-ctx-res-val ctx)))
                                          (begin
                                              (parse-ctx-res-val-set! ctx (list sv_55 sv_57 sv_59 sv_61))
                                              sp_60))
                                        #f)))
                              #f)))
                    #f)))
          #f))))
      (if rdec_62
          (c99ds-decorate-rule 'typedef_declaration ctx env pos rdec_62 (parse-ctx-res-val ctx))
          #f)))))

;;; Rule: declaration_specifiers [memo]
(define (c99ds-declaration_specifiers ctx env pos)
  (peg-ds:rule-memo ctx 'declaration_specifiers pos
    (lambda ()
      (or
      (c99ds-explicit_declaration_specifiers ctx env pos)
      (c99ds-typedef_declaration_specifiers ctx env pos)))))

;;; Rule: explicit_declaration_specifiers [memo]
(define (c99ds-explicit_declaration_specifiers ctx env pos)
  (peg-ds:rule-memo ctx 'explicit_declaration_specifiers pos
    (lambda ()
      (let ((rdec_101 (let ((sp_63 (let rloop_65 ((rcur_66 pos) (racc_67 '()))
            (let ((rnext_68 (let ((sp_69 (c99ds-decl_prefix ctx env rcur_66)))
                  (if sp_69
                      (let ((sv_70 (parse-ctx-res-val ctx)))
                        (let ((sp_71 (c99ds-ws ctx env sp_69)))
                            (if sp_71
                                (let ((sv_72 (parse-ctx-res-val ctx)))
                                  (begin
                                      (parse-ctx-res-val-set! ctx (list sv_70 sv_72))
                                      sp_71))
                                #f)))
                      #f))))
              (if (and rnext_68 (> rnext_68 rcur_66))
                  (rloop_65 rnext_68 (cons (parse-ctx-res-val ctx) racc_67))
                  (begin (parse-ctx-res-val-set! ctx (reverse racc_67)) rcur_66))))))
      (if sp_63
          (let ((sv_64 (parse-ctx-res-val ctx)))
            (let ((sp_73 (or
                      (let ((sp_75 (c99ds-builtin_type_specifier ctx env sp_63)))
                          (if sp_75
                              (let ((sv_76 (parse-ctx-res-val ctx)))
                                (let ((sp_77 (let rloop_79 ((rcur_80 sp_75) (racc_81 '()))
                                          (let ((rnext_82 (let ((sp_83 (c99ds-ws ctx env rcur_80)))
                                                (if sp_83
                                                    (let ((sv_84 (parse-ctx-res-val ctx)))
                                                      (let ((sp_85 (or
                                                                (c99ds-decl_prefix ctx env sp_83)
                                                                (c99ds-builtin_type_specifier ctx env sp_83))))
                                                          (if sp_85
                                                              (let ((sv_86 (parse-ctx-res-val ctx)))
                                                                (begin
                                                                    (parse-ctx-res-val-set! ctx (list sv_84 sv_86))
                                                                    sp_85))
                                                              #f)))
                                                    #f))))
                                            (if (and rnext_82 (> rnext_82 rcur_80))
                                                (rloop_79 rnext_82 (cons (parse-ctx-res-val ctx) racc_81))
                                                (begin (parse-ctx-res-val-set! ctx (reverse racc_81)) rcur_80))))))
                                    (if sp_77
                                        (let ((sv_78 (parse-ctx-res-val ctx)))
                                          (begin
                                              (parse-ctx-res-val-set! ctx (list sv_76 sv_78))
                                              sp_77))
                                        #f)))
                              #f))
                      (let ((sp_87 (or
                                (c99ds-aggregate_or_enum_specifier ctx env sp_63)
                                (c99ds-typeof_specifier ctx env sp_63))))
                          (if sp_87
                              (let ((sv_88 (parse-ctx-res-val ctx)))
                                (let ((sp_89 (let rloop_91 ((rcur_92 sp_87) (racc_93 '()))
                                          (let ((rnext_94 (let ((sp_95 (c99ds-ws ctx env rcur_92)))
                                                (if sp_95
                                                    (let ((sv_96 (parse-ctx-res-val ctx)))
                                                      (let ((sp_97 (c99ds-decl_prefix ctx env sp_95)))
                                                          (if sp_97
                                                              (let ((sv_98 (parse-ctx-res-val ctx)))
                                                                (begin
                                                                    (parse-ctx-res-val-set! ctx (list sv_96 sv_98))
                                                                    sp_97))
                                                              #f)))
                                                    #f))))
                                            (if (and rnext_94 (> rnext_94 rcur_92))
                                                (rloop_91 rnext_94 (cons (parse-ctx-res-val ctx) racc_93))
                                                (begin (parse-ctx-res-val-set! ctx (reverse racc_93)) rcur_92))))))
                                    (if sp_89
                                        (let ((sv_90 (parse-ctx-res-val ctx)))
                                          (begin
                                              (parse-ctx-res-val-set! ctx (list sv_88 sv_90))
                                              sp_89))
                                        #f)))
                              #f)))))
                (if sp_73
                    (let ((sv_74 (parse-ctx-res-val ctx)))
                      (let ((sp_99 (c99ds-ws ctx env sp_73)))
                          (if sp_99
                              (let ((sv_100 (parse-ctx-res-val ctx)))
                                (begin
                                    (parse-ctx-res-val-set! ctx (list sv_64 sv_74 sv_100))
                                    sp_99))
                              #f)))
                    #f)))
          #f))))
      (if rdec_101
          (c99ds-decorate-rule 'explicit_declaration_specifiers ctx env pos rdec_101 (parse-ctx-res-val ctx))
          #f)))))

;;; Rule: typedef_declaration_specifiers [memo]
(define (c99ds-typedef_declaration_specifiers ctx env pos)
  (peg-ds:rule-memo ctx 'typedef_declaration_specifiers pos
    (lambda ()
      (let ((rdec_126 (let ((sp_102 (let rloop_104 ((rcur_105 pos) (racc_106 '()))
            (let ((rnext_107 (let ((sp_108 (c99ds-decl_prefix ctx env rcur_105)))
                  (if sp_108
                      (let ((sv_109 (parse-ctx-res-val ctx)))
                        (let ((sp_110 (c99ds-ws ctx env sp_108)))
                            (if sp_110
                                (let ((sv_111 (parse-ctx-res-val ctx)))
                                  (begin
                                      (parse-ctx-res-val-set! ctx (list sv_109 sv_111))
                                      sp_110))
                                #f)))
                      #f))))
              (if (and rnext_107 (> rnext_107 rcur_105))
                  (rloop_104 rnext_107 (cons (parse-ctx-res-val ctx) racc_106))
                  (begin (parse-ctx-res-val-set! ctx (reverse racc_106)) rcur_105))))))
      (if sp_102
          (let ((sv_103 (parse-ctx-res-val ctx)))
            (let ((sp_112 (c99ds-typedef_name ctx env sp_102)))
                (if sp_112
                    (let ((sv_113 (parse-ctx-res-val ctx)))
                      (let ((sp_114 (let rloop_116 ((rcur_117 sp_112) (racc_118 '()))
                                (let ((rnext_119 (let ((sp_120 (c99ds-ws ctx env rcur_117)))
                                      (if sp_120
                                          (let ((sv_121 (parse-ctx-res-val ctx)))
                                            (let ((sp_122 (c99ds-decl_prefix ctx env sp_120)))
                                                (if sp_122
                                                    (let ((sv_123 (parse-ctx-res-val ctx)))
                                                      (begin
                                                          (parse-ctx-res-val-set! ctx (list sv_121 sv_123))
                                                          sp_122))
                                                    #f)))
                                          #f))))
                                  (if (and rnext_119 (> rnext_119 rcur_117))
                                      (rloop_116 rnext_119 (cons (parse-ctx-res-val ctx) racc_118))
                                      (begin (parse-ctx-res-val-set! ctx (reverse racc_118)) rcur_117))))))
                          (if sp_114
                              (let ((sv_115 (parse-ctx-res-val ctx)))
                                (let ((sp_124 (c99ds-ws ctx env sp_114)))
                                    (if sp_124
                                        (let ((sv_125 (parse-ctx-res-val ctx)))
                                          (begin
                                              (parse-ctx-res-val-set! ctx (list sv_103 sv_113 sv_115 sv_125))
                                              sp_124))
                                        #f)))
                              #f)))
                    #f)))
          #f))))
      (if rdec_126
          (c99ds-decorate-rule 'typedef_declaration_specifiers ctx env pos rdec_126 (parse-ctx-res-val ctx))
          #f)))))

;;; Rule: decl_prefix [memo]
(define (c99ds-decl_prefix ctx env pos)
  (peg-ds:rule-memo ctx 'decl_prefix pos
    (lambda ()
      (or
      (c99ds-storage_class_specifier ctx env pos)
      (c99ds-type_qualifier ctx env pos)
      (c99ds-function_specifier ctx env pos)
      (let ((sp_127 (peg-ds:lit ctx pos "__extension__" 13 #\_ "'__extension__'")))
          (if sp_127
              (let ((sv_128 (parse-ctx-res-val ctx)))
                (let ((sp_129 (let ((pred_131 (c99ds-ident_cont ctx env sp_127)))
                          (if pred_131
                              #f
                              (begin (parse-ctx-res-val-set! ctx #t) sp_127)))))
                    (if sp_129
                        (let ((sv_130 (parse-ctx-res-val ctx)))
                          (begin
                              (parse-ctx-res-val-set! ctx (list sv_128 sv_130))
                              sp_129))
                        #f)))
              #f))
      (c99ds-gnu_attribute ctx env pos)))))

;;; Rule: typeof_specifier [memo]
(define (c99ds-typeof_specifier ctx env pos)
  (peg-ds:rule-memo ctx 'typeof_specifier pos
    (lambda ()
      (let ((rdec_149 (let ((sp_132 (or
            (peg-ds:lit ctx pos "__typeof__" 10 #\_ "'__typeof__'")
            (peg-ds:lit ctx pos "__typeof" 8 #\_ "'__typeof'")
            (peg-ds:lit ctx pos "typeof" 6 #\t "'typeof'"))))
      (if sp_132
          (let ((sv_133 (parse-ctx-res-val ctx)))
            (let ((sp_134 (let ((pred_136 (c99ds-ident_cont ctx env sp_132)))
                      (if pred_136
                          #f
                          (begin (parse-ctx-res-val-set! ctx #t) sp_132)))))
                (if sp_134
                    (let ((sv_135 (parse-ctx-res-val ctx)))
                      (let ((sp_137 (c99ds-ws ctx env sp_134)))
                          (if sp_137
                              (let ((sv_138 (parse-ctx-res-val ctx)))
                                (let ((sp_139 (peg-ds:lit1 ctx sp_137 #\( "(" "'('")))
                                    (if sp_139
                                        (let ((sv_140 (parse-ctx-res-val ctx)))
                                          (let ((sp_141 (c99ds-ws ctx env sp_139)))
                                              (if sp_141
                                                  (let ((sv_142 (parse-ctx-res-val ctx)))
                                                    (let ((sp_143 (or
                                                              (c99ds-type_name ctx env sp_141)
                                                              (c99ds-expr ctx env sp_141))))
                                                        (if sp_143
                                                            (let ((sv_144 (parse-ctx-res-val ctx)))
                                                              (let ((sp_145 (peg-ds:lit1 ctx sp_143 #\) ")" "')'")))
                                                                  (if sp_145
                                                                      (let ((sv_146 (parse-ctx-res-val ctx)))
                                                                        (let ((sp_147 (c99ds-ws ctx env sp_145)))
                                                                            (if sp_147
                                                                                (let ((sv_148 (parse-ctx-res-val ctx)))
                                                                                  (begin
                                                                                      (parse-ctx-res-val-set! ctx (list sv_133 sv_135 sv_138 sv_140 sv_142 sv_144 sv_146 sv_148))
                                                                                      sp_147))
                                                                                #f)))
                                                                      #f)))
                                                            #f)))
                                                  #f)))
                                        #f)))
                              #f)))
                    #f)))
          #f))))
      (if rdec_149
          (c99ds-decorate-rule 'typeof_specifier ctx env pos rdec_149 (parse-ctx-res-val ctx))
          #f)))))

;;; Rule: gnu_attribute [memo]
(define (c99ds-gnu_attribute ctx env pos)
  (peg-ds:rule-memo ctx 'gnu_attribute pos
    (lambda ()
      (let ((rdec_176 (let ((sp_150 (or
            (peg-ds:lit ctx pos "__attribute__" 13 #\_ "'__attribute__'")
            (peg-ds:lit ctx pos "__attribute" 11 #\_ "'__attribute'"))))
      (if sp_150
          (let ((sv_151 (parse-ctx-res-val ctx)))
            (let ((sp_152 (let ((pred_154 (c99ds-ident_cont ctx env sp_150)))
                      (if pred_154
                          #f
                          (begin (parse-ctx-res-val-set! ctx #t) sp_150)))))
                (if sp_152
                    (let ((sv_153 (parse-ctx-res-val ctx)))
                      (let ((sp_155 (c99ds-ws ctx env sp_152)))
                          (if sp_155
                              (let ((sv_156 (parse-ctx-res-val ctx)))
                                (let ((sp_157 (peg-ds:lit1 ctx sp_155 #\( "(" "'('")))
                                    (if sp_157
                                        (let ((sv_158 (parse-ctx-res-val ctx)))
                                          (let ((sp_159 (c99ds-ws ctx env sp_157)))
                                              (if sp_159
                                                  (let ((sv_160 (parse-ctx-res-val ctx)))
                                                    (let ((sp_161 (peg-ds:lit1 ctx sp_159 #\( "(" "'('")))
                                                        (if sp_161
                                                            (let ((sv_162 (parse-ctx-res-val ctx)))
                                                              (let ((sp_163 (c99ds-ws ctx env sp_161)))
                                                                  (if sp_163
                                                                      (let ((sv_164 (parse-ctx-res-val ctx)))
                                                                        (let ((sp_165 (let ((opt_167 (c99ds-attr_arg_list ctx env sp_163)))
                                                                                  (if opt_167
                                                                                      opt_167
                                                                                      (begin (parse-ctx-res-val-set! ctx #f) sp_163)))))
                                                                            (if sp_165
                                                                                (let ((sv_166 (parse-ctx-res-val ctx)))
                                                                                  (let ((sp_168 (peg-ds:lit1 ctx sp_165 #\) ")" "')'")))
                                                                                      (if sp_168
                                                                                          (let ((sv_169 (parse-ctx-res-val ctx)))
                                                                                            (let ((sp_170 (c99ds-ws ctx env sp_168)))
                                                                                                (if sp_170
                                                                                                    (let ((sv_171 (parse-ctx-res-val ctx)))
                                                                                                      (let ((sp_172 (peg-ds:lit1 ctx sp_170 #\) ")" "')'")))
                                                                                                          (if sp_172
                                                                                                              (let ((sv_173 (parse-ctx-res-val ctx)))
                                                                                                                (let ((sp_174 (c99ds-ws ctx env sp_172)))
                                                                                                                    (if sp_174
                                                                                                                        (let ((sv_175 (parse-ctx-res-val ctx)))
                                                                                                                          (begin
                                                                                                                              (parse-ctx-res-val-set! ctx (list sv_151 sv_153 sv_156 sv_158 sv_160 sv_162 sv_164 sv_166 sv_169 sv_171 sv_173 sv_175))
                                                                                                                              sp_174))
                                                                                                                        #f)))
                                                                                                              #f)))
                                                                                                    #f)))
                                                                                          #f)))
                                                                                #f)))
                                                                      #f)))
                                                            #f)))
                                                  #f)))
                                        #f)))
                              #f)))
                    #f)))
          #f))))
      (if rdec_176
          (c99ds-decorate-rule 'gnu_attribute ctx env pos rdec_176 (parse-ctx-res-val ctx))
          #f)))))

;;; Rule: attr_arg_list [memo]
(define (c99ds-attr_arg_list ctx env pos)
  (peg-ds:rule-memo ctx 'attr_arg_list pos
    (lambda ()
      (let ((rdec_193 (let ((sp_177 (let ((np_179 (c99ds-attr_arg ctx env pos)))
            (if np_179
                (begin
                  (parse-ctx-res-val-set! ctx (cons 'first (parse-ctx-res-val ctx)))
                  np_179)
                #f))))
      (if sp_177
          (let ((sv_178 (parse-ctx-res-val ctx)))
            (let ((sp_180 (let ((np_182 (let rloop_183 ((rcur_184 sp_177) (racc_185 '()))
                            (let ((rnext_186 (let ((sp_187 (peg-ds:lit1 ctx rcur_184 #\, "," "','")))
                                  (if sp_187
                                      (let ((sv_188 (parse-ctx-res-val ctx)))
                                        (let ((sp_189 (c99ds-ws ctx env sp_187)))
                                            (if sp_189
                                                (let ((sv_190 (parse-ctx-res-val ctx)))
                                                  (let ((sp_191 (c99ds-attr_arg ctx env sp_189)))
                                                      (if sp_191
                                                          (let ((sv_192 (parse-ctx-res-val ctx)))
                                                            (begin
                                                                (parse-ctx-res-val-set! ctx (list sv_188 sv_190 sv_192))
                                                                sp_191))
                                                          #f)))
                                                #f)))
                                      #f))))
                              (if (and rnext_186 (> rnext_186 rcur_184))
                                  (rloop_183 rnext_186 (cons (parse-ctx-res-val ctx) racc_185))
                                  (begin (parse-ctx-res-val-set! ctx (reverse racc_185)) rcur_184))))))
                      (if np_182
                          (begin
                            (parse-ctx-res-val-set! ctx (cons 'rest (parse-ctx-res-val ctx)))
                            np_182)
                          #f))))
                (if sp_180
                    (let ((sv_181 (parse-ctx-res-val ctx)))
                      (begin
                          (parse-ctx-res-val-set! ctx (list sv_178 sv_181))
                          sp_180))
                    #f)))
          #f))))
      (if rdec_193
          (c99ds-decorate-rule 'attr_arg_list ctx env pos rdec_193 (parse-ctx-res-val ctx))
          #f)))))

;;; Rule: attr_arg [memo]
(define (c99ds-attr_arg ctx env pos)
  (peg-ds:rule-memo ctx 'attr_arg pos
    (lambda ()
      (let ((rdec_200 (let ((rp1_198 (c99ds-attr_token ctx env pos)))
      (if rp1_198
          (let ((rv1_199 (parse-ctx-res-val ctx)))
            (if (<= rp1_198 pos)
                (begin (parse-ctx-res-val-set! ctx (list rv1_199)) rp1_198)
                (let rloop_194 ((rcur_195 rp1_198) (racc_196 (list rv1_199)))
                  (let ((rnext_197 (c99ds-attr_token ctx env rcur_195)))
                    (if (and rnext_197 (> rnext_197 rcur_195))
                        (rloop_194 rnext_197 (cons (parse-ctx-res-val ctx) racc_196))
                        (begin (parse-ctx-res-val-set! ctx (reverse racc_196)) rcur_195))))))
          #f))))
      (if rdec_200
          (c99ds-decorate-rule 'attr_arg ctx env pos rdec_200 (parse-ctx-res-val ctx))
          #f)))))

;;; Rule: attr_token [memo]
(define (c99ds-attr_token ctx env pos)
  (peg-ds:rule-memo ctx 'attr_token pos
    (lambda ()
      (or
      (let ((sp_201 (peg-ds:lit1 ctx pos #\( "(" "'('")))
          (if sp_201
              (let ((sv_202 (parse-ctx-res-val ctx)))
                (let ((sp_203 (c99ds-ws ctx env sp_201)))
                    (if sp_203
                        (let ((sv_204 (parse-ctx-res-val ctx)))
                          (let ((sp_205 (let rloop_207 ((rcur_208 sp_203) (racc_209 '()))
                                    (let ((rnext_210 (c99ds-attr_balanced ctx env rcur_208)))
                                      (if (and rnext_210 (> rnext_210 rcur_208))
                                          (rloop_207 rnext_210 (cons (parse-ctx-res-val ctx) racc_209))
                                          (begin (parse-ctx-res-val-set! ctx (reverse racc_209)) rcur_208))))))
                              (if sp_205
                                  (let ((sv_206 (parse-ctx-res-val ctx)))
                                    (let ((sp_211 (peg-ds:lit1 ctx sp_205 #\) ")" "')'")))
                                        (if sp_211
                                            (let ((sv_212 (parse-ctx-res-val ctx)))
                                              (let ((sp_213 (c99ds-ws ctx env sp_211)))
                                                  (if sp_213
                                                      (let ((sv_214 (parse-ctx-res-val ctx)))
                                                        (begin
                                                            (parse-ctx-res-val-set! ctx (list sv_202 sv_204 sv_206 sv_212 sv_214))
                                                            sp_213))
                                                      #f)))
                                            #f)))
                                  #f)))
                        #f)))
              #f))
      (let ((sp_215 (peg-ds:lit1 ctx pos #\[ "[" "'['")))
          (if sp_215
              (let ((sv_216 (parse-ctx-res-val ctx)))
                (let ((sp_217 (c99ds-ws ctx env sp_215)))
                    (if sp_217
                        (let ((sv_218 (parse-ctx-res-val ctx)))
                          (let ((sp_219 (let rloop_221 ((rcur_222 sp_217) (racc_223 '()))
                                    (let ((rnext_224 (c99ds-attr_balanced ctx env rcur_222)))
                                      (if (and rnext_224 (> rnext_224 rcur_222))
                                          (rloop_221 rnext_224 (cons (parse-ctx-res-val ctx) racc_223))
                                          (begin (parse-ctx-res-val-set! ctx (reverse racc_223)) rcur_222))))))
                              (if sp_219
                                  (let ((sv_220 (parse-ctx-res-val ctx)))
                                    (let ((sp_225 (peg-ds:lit1 ctx sp_219 #\] "]" "']'")))
                                        (if sp_225
                                            (let ((sv_226 (parse-ctx-res-val ctx)))
                                              (let ((sp_227 (c99ds-ws ctx env sp_225)))
                                                  (if sp_227
                                                      (let ((sv_228 (parse-ctx-res-val ctx)))
                                                        (begin
                                                            (parse-ctx-res-val-set! ctx (list sv_216 sv_218 sv_220 sv_226 sv_228))
                                                            sp_227))
                                                      #f)))
                                            #f)))
                                  #f)))
                        #f)))
              #f))
      (let ((sp_229 (c99ds-string_literal ctx env pos)))
          (if sp_229
              (let ((sv_230 (parse-ctx-res-val ctx)))
                (let ((sp_231 (c99ds-ws ctx env sp_229)))
                    (if sp_231
                        (let ((sv_232 (parse-ctx-res-val ctx)))
                          (begin
                              (parse-ctx-res-val-set! ctx (list sv_230 sv_232))
                              sp_231))
                        #f)))
              #f))
      (let ((sp_233 (c99ds-constant ctx env pos)))
          (if sp_233
              (let ((sv_234 (parse-ctx-res-val ctx)))
                (let ((sp_235 (c99ds-ws ctx env sp_233)))
                    (if sp_235
                        (let ((sv_236 (parse-ctx-res-val ctx)))
                          (begin
                              (parse-ctx-res-val-set! ctx (list sv_234 sv_236))
                              sp_235))
                        #f)))
              #f))
      (let ((sp_237 (c99ds-c99_keyword ctx env pos)))
          (if sp_237
              (let ((sv_238 (parse-ctx-res-val ctx)))
                (let ((sp_239 (c99ds-ws ctx env sp_237)))
                    (if sp_239
                        (let ((sv_240 (parse-ctx-res-val ctx)))
                          (begin
                              (parse-ctx-res-val-set! ctx (list sv_238 sv_240))
                              sp_239))
                        #f)))
              #f))
      (let ((sp_241 (c99ds-identifier ctx env pos)))
          (if sp_241
              (let ((sv_242 (parse-ctx-res-val ctx)))
                (let ((sp_243 (c99ds-ws ctx env sp_241)))
                    (if sp_243
                        (let ((sv_244 (parse-ctx-res-val ctx)))
                          (begin
                              (parse-ctx-res-val-set! ctx (list sv_242 sv_244))
                              sp_243))
                        #f)))
              #f))
      (let ((sp_245 (let ((pred_247 (or
                      (peg-ds:lit1 ctx pos #\( "(" "'('")
                      (peg-ds:lit1 ctx pos #\) ")" "')'")
                      (peg-ds:lit1 ctx pos #\[ "[" "'['")
                      (peg-ds:lit1 ctx pos #\] "]" "']'")
                      (peg-ds:lit1 ctx pos #\{ "{" "'{'")
                      (peg-ds:lit1 ctx pos #\} "}" "'}'")
                      (peg-ds:lit1 ctx pos #\, "," "','"))))
                (if pred_247
                    #f
                    (begin (parse-ctx-res-val-set! ctx #t) pos)))))
          (if sp_245
              (let ((sv_246 (parse-ctx-res-val ctx)))
                (let ((sp_248 (c99ds-c99_punctuator ctx env sp_245)))
                    (if sp_248
                        (let ((sv_249 (parse-ctx-res-val ctx)))
                          (let ((sp_250 (c99ds-ws ctx env sp_248)))
                              (if sp_250
                                  (let ((sv_251 (parse-ctx-res-val ctx)))
                                    (begin
                                        (parse-ctx-res-val-set! ctx (list sv_246 sv_249 sv_251))
                                        sp_250))
                                  #f)))
                        #f)))
              #f))))))

;;; Rule: attr_balanced [memo]
(define (c99ds-attr_balanced ctx env pos)
  (peg-ds:rule-memo ctx 'attr_balanced pos
    (lambda ()
      (or
      (let ((sp_252 (peg-ds:lit1 ctx pos #\( "(" "'('")))
          (if sp_252
              (let ((sv_253 (parse-ctx-res-val ctx)))
                (let ((sp_254 (c99ds-ws ctx env sp_252)))
                    (if sp_254
                        (let ((sv_255 (parse-ctx-res-val ctx)))
                          (let ((sp_256 (let rloop_258 ((rcur_259 sp_254) (racc_260 '()))
                                    (let ((rnext_261 (c99ds-attr_balanced ctx env rcur_259)))
                                      (if (and rnext_261 (> rnext_261 rcur_259))
                                          (rloop_258 rnext_261 (cons (parse-ctx-res-val ctx) racc_260))
                                          (begin (parse-ctx-res-val-set! ctx (reverse racc_260)) rcur_259))))))
                              (if sp_256
                                  (let ((sv_257 (parse-ctx-res-val ctx)))
                                    (let ((sp_262 (peg-ds:lit1 ctx sp_256 #\) ")" "')'")))
                                        (if sp_262
                                            (let ((sv_263 (parse-ctx-res-val ctx)))
                                              (let ((sp_264 (c99ds-ws ctx env sp_262)))
                                                  (if sp_264
                                                      (let ((sv_265 (parse-ctx-res-val ctx)))
                                                        (begin
                                                            (parse-ctx-res-val-set! ctx (list sv_253 sv_255 sv_257 sv_263 sv_265))
                                                            sp_264))
                                                      #f)))
                                            #f)))
                                  #f)))
                        #f)))
              #f))
      (let ((sp_266 (peg-ds:lit1 ctx pos #\[ "[" "'['")))
          (if sp_266
              (let ((sv_267 (parse-ctx-res-val ctx)))
                (let ((sp_268 (c99ds-ws ctx env sp_266)))
                    (if sp_268
                        (let ((sv_269 (parse-ctx-res-val ctx)))
                          (let ((sp_270 (let rloop_272 ((rcur_273 sp_268) (racc_274 '()))
                                    (let ((rnext_275 (c99ds-attr_balanced ctx env rcur_273)))
                                      (if (and rnext_275 (> rnext_275 rcur_273))
                                          (rloop_272 rnext_275 (cons (parse-ctx-res-val ctx) racc_274))
                                          (begin (parse-ctx-res-val-set! ctx (reverse racc_274)) rcur_273))))))
                              (if sp_270
                                  (let ((sv_271 (parse-ctx-res-val ctx)))
                                    (let ((sp_276 (peg-ds:lit1 ctx sp_270 #\] "]" "']'")))
                                        (if sp_276
                                            (let ((sv_277 (parse-ctx-res-val ctx)))
                                              (let ((sp_278 (c99ds-ws ctx env sp_276)))
                                                  (if sp_278
                                                      (let ((sv_279 (parse-ctx-res-val ctx)))
                                                        (begin
                                                            (parse-ctx-res-val-set! ctx (list sv_267 sv_269 sv_271 sv_277 sv_279))
                                                            sp_278))
                                                      #f)))
                                            #f)))
                                  #f)))
                        #f)))
              #f))
      (let ((sp_280 (c99ds-string_literal ctx env pos)))
          (if sp_280
              (let ((sv_281 (parse-ctx-res-val ctx)))
                (let ((sp_282 (c99ds-ws ctx env sp_280)))
                    (if sp_282
                        (let ((sv_283 (parse-ctx-res-val ctx)))
                          (begin
                              (parse-ctx-res-val-set! ctx (list sv_281 sv_283))
                              sp_282))
                        #f)))
              #f))
      (let ((sp_284 (c99ds-constant ctx env pos)))
          (if sp_284
              (let ((sv_285 (parse-ctx-res-val ctx)))
                (let ((sp_286 (c99ds-ws ctx env sp_284)))
                    (if sp_286
                        (let ((sv_287 (parse-ctx-res-val ctx)))
                          (begin
                              (parse-ctx-res-val-set! ctx (list sv_285 sv_287))
                              sp_286))
                        #f)))
              #f))
      (let ((sp_288 (c99ds-c99_keyword ctx env pos)))
          (if sp_288
              (let ((sv_289 (parse-ctx-res-val ctx)))
                (let ((sp_290 (c99ds-ws ctx env sp_288)))
                    (if sp_290
                        (let ((sv_291 (parse-ctx-res-val ctx)))
                          (begin
                              (parse-ctx-res-val-set! ctx (list sv_289 sv_291))
                              sp_290))
                        #f)))
              #f))
      (let ((sp_292 (c99ds-identifier ctx env pos)))
          (if sp_292
              (let ((sv_293 (parse-ctx-res-val ctx)))
                (let ((sp_294 (c99ds-ws ctx env sp_292)))
                    (if sp_294
                        (let ((sv_295 (parse-ctx-res-val ctx)))
                          (begin
                              (parse-ctx-res-val-set! ctx (list sv_293 sv_295))
                              sp_294))
                        #f)))
              #f))
      (let ((sp_296 (peg-ds:lit1 ctx pos #\, "," "','")))
          (if sp_296
              (let ((sv_297 (parse-ctx-res-val ctx)))
                (let ((sp_298 (c99ds-ws ctx env sp_296)))
                    (if sp_298
                        (let ((sv_299 (parse-ctx-res-val ctx)))
                          (begin
                              (parse-ctx-res-val-set! ctx (list sv_297 sv_299))
                              sp_298))
                        #f)))
              #f))
      (let ((sp_300 (let ((pred_302 (or
                      (peg-ds:lit1 ctx pos #\( "(" "'('")
                      (peg-ds:lit1 ctx pos #\) ")" "')'")
                      (peg-ds:lit1 ctx pos #\[ "[" "'['")
                      (peg-ds:lit1 ctx pos #\] "]" "']'")
                      (peg-ds:lit1 ctx pos #\{ "{" "'{'")
                      (peg-ds:lit1 ctx pos #\} "}" "'}'")
                      (peg-ds:lit1 ctx pos #\, "," "','"))))
                (if pred_302
                    #f
                    (begin (parse-ctx-res-val-set! ctx #t) pos)))))
          (if sp_300
              (let ((sv_301 (parse-ctx-res-val ctx)))
                (let ((sp_303 (c99ds-c99_punctuator ctx env sp_300)))
                    (if sp_303
                        (let ((sv_304 (parse-ctx-res-val ctx)))
                          (let ((sp_305 (c99ds-ws ctx env sp_303)))
                              (if sp_305
                                  (let ((sv_306 (parse-ctx-res-val ctx)))
                                    (begin
                                        (parse-ctx-res-val-set! ctx (list sv_301 sv_304 sv_306))
                                        sp_305))
                                  #f)))
                        #f)))
              #f))))))

;;; Rule: decl_asm_label [bare]
(define (c99ds-decl_asm_label ctx env pos)
  (let ((rdec_324 (let ((sp_307 (or
            (peg-ds:lit ctx pos "__asm__" 7 #\_ "'__asm__'")
            (peg-ds:lit ctx pos "__asm" 5 #\_ "'__asm'")
            (peg-ds:lit ctx pos "asm" 3 #\a "'asm'"))))
      (if sp_307
          (let ((sv_308 (parse-ctx-res-val ctx)))
            (let ((sp_309 (let ((pred_311 (c99ds-ident_cont ctx env sp_307)))
                      (if pred_311
                          #f
                          (begin (parse-ctx-res-val-set! ctx #t) sp_307)))))
                (if sp_309
                    (let ((sv_310 (parse-ctx-res-val ctx)))
                      (let ((sp_312 (c99ds-ws ctx env sp_309)))
                          (if sp_312
                              (let ((sv_313 (parse-ctx-res-val ctx)))
                                (let ((sp_314 (peg-ds:lit1 ctx sp_312 #\( "(" "'('")))
                                    (if sp_314
                                        (let ((sv_315 (parse-ctx-res-val ctx)))
                                          (let ((sp_316 (c99ds-ws ctx env sp_314)))
                                              (if sp_316
                                                  (let ((sv_317 (parse-ctx-res-val ctx)))
                                                    (let ((sp_318 (c99ds-asm_template ctx env sp_316)))
                                                        (if sp_318
                                                            (let ((sv_319 (parse-ctx-res-val ctx)))
                                                              (let ((sp_320 (peg-ds:lit1 ctx sp_318 #\) ")" "')'")))
                                                                  (if sp_320
                                                                      (let ((sv_321 (parse-ctx-res-val ctx)))
                                                                        (let ((sp_322 (c99ds-ws ctx env sp_320)))
                                                                            (if sp_322
                                                                                (let ((sv_323 (parse-ctx-res-val ctx)))
                                                                                  (begin
                                                                                      (parse-ctx-res-val-set! ctx (list sv_308 sv_310 sv_313 sv_315 sv_317 sv_319 sv_321 sv_323))
                                                                                      sp_322))
                                                                                #f)))
                                                                      #f)))
                                                            #f)))
                                                  #f)))
                                        #f)))
                              #f)))
                    #f)))
          #f))))
      (if rdec_324
          (c99ds-decorate-rule 'decl_asm_label ctx env pos rdec_324 (parse-ctx-res-val ctx))
          #f)))

;;; Rule: init_declarator_list [memo]
(define (c99ds-init_declarator_list ctx env pos)
  (peg-ds:rule-memo ctx 'init_declarator_list pos
    (lambda ()
      (let ((rdec_341 (let ((sp_325 (let ((np_327 (c99ds-init_declarator ctx env pos)))
            (if np_327
                (begin
                  (parse-ctx-res-val-set! ctx (cons 'first (parse-ctx-res-val ctx)))
                  np_327)
                #f))))
      (if sp_325
          (let ((sv_326 (parse-ctx-res-val ctx)))
            (let ((sp_328 (let ((np_330 (let rloop_331 ((rcur_332 sp_325) (racc_333 '()))
                            (let ((rnext_334 (let ((sp_335 (peg-ds:lit1 ctx rcur_332 #\, "," "','")))
                                  (if sp_335
                                      (let ((sv_336 (parse-ctx-res-val ctx)))
                                        (let ((sp_337 (c99ds-ws ctx env sp_335)))
                                            (if sp_337
                                                (let ((sv_338 (parse-ctx-res-val ctx)))
                                                  (let ((sp_339 (c99ds-init_declarator ctx env sp_337)))
                                                      (if sp_339
                                                          (let ((sv_340 (parse-ctx-res-val ctx)))
                                                            (begin
                                                                (parse-ctx-res-val-set! ctx (list sv_336 sv_338 sv_340))
                                                                sp_339))
                                                          #f)))
                                                #f)))
                                      #f))))
                              (if (and rnext_334 (> rnext_334 rcur_332))
                                  (rloop_331 rnext_334 (cons (parse-ctx-res-val ctx) racc_333))
                                  (begin (parse-ctx-res-val-set! ctx (reverse racc_333)) rcur_332))))))
                      (if np_330
                          (begin
                            (parse-ctx-res-val-set! ctx (cons 'rest (parse-ctx-res-val ctx)))
                            np_330)
                          #f))))
                (if sp_328
                    (let ((sv_329 (parse-ctx-res-val ctx)))
                      (begin
                          (parse-ctx-res-val-set! ctx (list sv_326 sv_329))
                          sp_328))
                    #f)))
          #f))))
      (if rdec_341
          (c99ds-decorate-rule 'init_declarator_list ctx env pos rdec_341 (parse-ctx-res-val ctx))
          #f)))))

;;; Rule: typedef_init_declarator_list [memo]
(define (c99ds-typedef_init_declarator_list ctx env pos)
  (peg-ds:rule-memo ctx 'typedef_init_declarator_list pos
    (lambda ()
      (let ((rdec_358 (let ((sp_342 (let ((np_344 (c99ds-typedef_init_declarator ctx env pos)))
            (if np_344
                (begin
                  (parse-ctx-res-val-set! ctx (cons 'first (parse-ctx-res-val ctx)))
                  np_344)
                #f))))
      (if sp_342
          (let ((sv_343 (parse-ctx-res-val ctx)))
            (let ((sp_345 (let ((np_347 (let rloop_348 ((rcur_349 sp_342) (racc_350 '()))
                            (let ((rnext_351 (let ((sp_352 (peg-ds:lit1 ctx rcur_349 #\, "," "','")))
                                  (if sp_352
                                      (let ((sv_353 (parse-ctx-res-val ctx)))
                                        (let ((sp_354 (c99ds-ws ctx env sp_352)))
                                            (if sp_354
                                                (let ((sv_355 (parse-ctx-res-val ctx)))
                                                  (let ((sp_356 (c99ds-init_declarator ctx env sp_354)))
                                                      (if sp_356
                                                          (let ((sv_357 (parse-ctx-res-val ctx)))
                                                            (begin
                                                                (parse-ctx-res-val-set! ctx (list sv_353 sv_355 sv_357))
                                                                sp_356))
                                                          #f)))
                                                #f)))
                                      #f))))
                              (if (and rnext_351 (> rnext_351 rcur_349))
                                  (rloop_348 rnext_351 (cons (parse-ctx-res-val ctx) racc_350))
                                  (begin (parse-ctx-res-val-set! ctx (reverse racc_350)) rcur_349))))))
                      (if np_347
                          (begin
                            (parse-ctx-res-val-set! ctx (cons 'rest (parse-ctx-res-val ctx)))
                            np_347)
                          #f))))
                (if sp_345
                    (let ((sv_346 (parse-ctx-res-val ctx)))
                      (begin
                          (parse-ctx-res-val-set! ctx (list sv_343 sv_346))
                          sp_345))
                    #f)))
          #f))))
      (if rdec_358
          (c99ds-decorate-rule 'typedef_init_declarator_list ctx env pos rdec_358 (parse-ctx-res-val ctx))
          #f)))))

;;; Rule: init_declarator [memo]
(define (c99ds-init_declarator ctx env pos)
  (peg-ds:rule-memo ctx 'init_declarator pos
    (lambda ()
      (let ((rdec_379 (let ((sp_359 (c99ds-declarator ctx env pos)))
      (if sp_359
          (let ((sv_360 (parse-ctx-res-val ctx)))
            (let ((sp_361 (let ((opt_363 (c99ds-decl_asm_label ctx env sp_359)))
                      (if opt_363
                          opt_363
                          (begin (parse-ctx-res-val-set! ctx #f) sp_359)))))
                (if sp_361
                    (let ((sv_362 (parse-ctx-res-val ctx)))
                      (let ((sp_364 (let rloop_366 ((rcur_367 sp_361) (racc_368 '()))
                                (let ((rnext_369 (c99ds-gnu_attribute ctx env rcur_367)))
                                  (if (and rnext_369 (> rnext_369 rcur_367))
                                      (rloop_366 rnext_369 (cons (parse-ctx-res-val ctx) racc_368))
                                      (begin (parse-ctx-res-val-set! ctx (reverse racc_368)) rcur_367))))))
                          (if sp_364
                              (let ((sv_365 (parse-ctx-res-val ctx)))
                                (let ((sp_370 (let ((opt_372 (let ((sp_373 (peg-ds:lit1 ctx sp_364 #\= "=" "'='")))
                                                (if sp_373
                                                    (let ((sv_374 (parse-ctx-res-val ctx)))
                                                      (let ((sp_375 (c99ds-ws ctx env sp_373)))
                                                          (if sp_375
                                                              (let ((sv_376 (parse-ctx-res-val ctx)))
                                                                (let ((sp_377 (c99ds-initializer ctx env sp_375)))
                                                                    (if sp_377
                                                                        (let ((sv_378 (parse-ctx-res-val ctx)))
                                                                          (begin
                                                                              (parse-ctx-res-val-set! ctx (list sv_374 sv_376 sv_378))
                                                                              sp_377))
                                                                        #f)))
                                                              #f)))
                                                    #f))))
                                          (if opt_372
                                              opt_372
                                              (begin (parse-ctx-res-val-set! ctx #f) sp_364)))))
                                    (if sp_370
                                        (let ((sv_371 (parse-ctx-res-val ctx)))
                                          (begin
                                              (parse-ctx-res-val-set! ctx (list sv_360 sv_362 sv_365 sv_371))
                                              sp_370))
                                        #f)))
                              #f)))
                    #f)))
          #f))))
      (if rdec_379
          (c99ds-decorate-rule 'init_declarator ctx env pos rdec_379 (parse-ctx-res-val ctx))
          #f)))))

;;; Rule: typedef_init_declarator [bare]
(define (c99ds-typedef_init_declarator ctx env pos)
  (c99ds-override-typedef-init-declarator ctx env pos))

;;; Rule: storage_class_specifier [bare]
(define (c99ds-storage_class_specifier ctx env pos)
  (let ((rdec_385 (let ((sp_380 (or
            (peg-ds:lit ctx pos "typedef" 7 #\t "'typedef'")
            (peg-ds:lit ctx pos "extern" 6 #\e "'extern'")
            (peg-ds:lit ctx pos "static" 6 #\s "'static'")
            (peg-ds:lit ctx pos "auto" 4 #\a "'auto'")
            (peg-ds:lit ctx pos "register" 8 #\r "'register'"))))
      (if sp_380
          (let ((sv_381 (parse-ctx-res-val ctx)))
            (let ((sp_382 (let ((pred_384 (c99ds-ident_cont ctx env sp_380)))
                      (if pred_384
                          #f
                          (begin (parse-ctx-res-val-set! ctx #t) sp_380)))))
                (if sp_382
                    (let ((sv_383 (parse-ctx-res-val ctx)))
                      (begin
                          (parse-ctx-res-val-set! ctx (list sv_381 sv_383))
                          sp_382))
                    #f)))
          #f))))
      (if rdec_385
          (c99ds-decorate-rule 'storage_class_specifier ctx env pos rdec_385 (parse-ctx-res-val ctx))
          #f)))

;;; Rule: builtin_type_specifier [bare]
(define (c99ds-builtin_type_specifier ctx env pos)
  (let ((rdec_391 (let ((sp_386 (or
            (peg-ds:lit ctx pos "void" 4 #\v "'void'")
            (peg-ds:lit ctx pos "char" 4 #\c "'char'")
            (peg-ds:lit ctx pos "short" 5 #\s "'short'")
            (peg-ds:lit ctx pos "int" 3 #\i "'int'")
            (peg-ds:lit ctx pos "long" 4 #\l "'long'")
            (peg-ds:lit ctx pos "float" 5 #\f "'float'")
            (peg-ds:lit ctx pos "double" 6 #\d "'double'")
            (peg-ds:lit ctx pos "__signed__" 10 #\_ "'__signed__'")
            (peg-ds:lit ctx pos "__signed" 8 #\_ "'__signed'")
            (peg-ds:lit ctx pos "signed" 6 #\s "'signed'")
            (peg-ds:lit ctx pos "unsigned" 8 #\u "'unsigned'")
            (peg-ds:lit ctx pos "_Bool" 5 #\_ "'_Bool'")
            (peg-ds:lit ctx pos "_Complex" 8 #\_ "'_Complex'")
            (peg-ds:lit ctx pos "_Imaginary" 10 #\_ "'_Imaginary'"))))
      (if sp_386
          (let ((sv_387 (parse-ctx-res-val ctx)))
            (let ((sp_388 (let ((pred_390 (c99ds-ident_cont ctx env sp_386)))
                      (if pred_390
                          #f
                          (begin (parse-ctx-res-val-set! ctx #t) sp_386)))))
                (if sp_388
                    (let ((sv_389 (parse-ctx-res-val ctx)))
                      (begin
                          (parse-ctx-res-val-set! ctx (list sv_387 sv_389))
                          sp_388))
                    #f)))
          #f))))
      (if rdec_391
          (c99ds-decorate-rule 'builtin_type_specifier ctx env pos rdec_391 (parse-ctx-res-val ctx))
          #f)))

;;; Rule: type_qualifier [bare]
(define (c99ds-type_qualifier ctx env pos)
  (let ((rdec_397 (let ((sp_392 (or
            (peg-ds:lit ctx pos "__const__" 9 #\_ "'__const__'")
            (peg-ds:lit ctx pos "__const" 7 #\_ "'__const'")
            (peg-ds:lit ctx pos "const" 5 #\c "'const'")
            (peg-ds:lit ctx pos "__restrict__" 12 #\_ "'__restrict__'")
            (peg-ds:lit ctx pos "__restrict" 10 #\_ "'__restrict'")
            (peg-ds:lit ctx pos "restrict" 8 #\r "'restrict'")
            (peg-ds:lit ctx pos "__volatile__" 12 #\_ "'__volatile__'")
            (peg-ds:lit ctx pos "__volatile" 10 #\_ "'__volatile'")
            (peg-ds:lit ctx pos "volatile" 8 #\v "'volatile'"))))
      (if sp_392
          (let ((sv_393 (parse-ctx-res-val ctx)))
            (let ((sp_394 (let ((pred_396 (c99ds-ident_cont ctx env sp_392)))
                      (if pred_396
                          #f
                          (begin (parse-ctx-res-val-set! ctx #t) sp_392)))))
                (if sp_394
                    (let ((sv_395 (parse-ctx-res-val ctx)))
                      (begin
                          (parse-ctx-res-val-set! ctx (list sv_393 sv_395))
                          sp_394))
                    #f)))
          #f))))
      (if rdec_397
          (c99ds-decorate-rule 'type_qualifier ctx env pos rdec_397 (parse-ctx-res-val ctx))
          #f)))

;;; Rule: function_specifier [bare]
(define (c99ds-function_specifier ctx env pos)
  (let ((rdec_403 (let ((sp_398 (or
            (peg-ds:lit ctx pos "__inline__" 10 #\_ "'__inline__'")
            (peg-ds:lit ctx pos "__inline" 8 #\_ "'__inline'")
            (peg-ds:lit ctx pos "inline" 6 #\i "'inline'"))))
      (if sp_398
          (let ((sv_399 (parse-ctx-res-val ctx)))
            (let ((sp_400 (let ((pred_402 (c99ds-ident_cont ctx env sp_398)))
                      (if pred_402
                          #f
                          (begin (parse-ctx-res-val-set! ctx #t) sp_398)))))
                (if sp_400
                    (let ((sv_401 (parse-ctx-res-val ctx)))
                      (begin
                          (parse-ctx-res-val-set! ctx (list sv_399 sv_401))
                          sp_400))
                    #f)))
          #f))))
      (if rdec_403
          (c99ds-decorate-rule 'function_specifier ctx env pos rdec_403 (parse-ctx-res-val ctx))
          #f)))

;;; Rule: aggregate_or_enum_specifier [memo]
(define (c99ds-aggregate_or_enum_specifier ctx env pos)
  (peg-ds:rule-memo ctx 'aggregate_or_enum_specifier pos
    (lambda ()
      (or
      (c99ds-struct_or_union_specifier ctx env pos)
      (c99ds-enum_specifier ctx env pos)))))

;;; Rule: struct_or_union_specifier [memo]
(define (c99ds-struct_or_union_specifier ctx env pos)
  (peg-ds:rule-memo ctx 'struct_or_union_specifier pos
    (lambda ()
      (let ((rdec_434 (or
      (let ((sp_404 (c99ds-struct_or_union ctx env pos)))
          (if sp_404
              (let ((sv_405 (parse-ctx-res-val ctx)))
                (let ((sp_406 (c99ds-ws ctx env sp_404)))
                    (if sp_406
                        (let ((sv_407 (parse-ctx-res-val ctx)))
                          (let ((sp_408 (let ((opt_410 (c99ds-identifier ctx env sp_406)))
                                    (if opt_410
                                        opt_410
                                        (begin (parse-ctx-res-val-set! ctx #f) sp_406)))))
                              (if sp_408
                                  (let ((sv_409 (parse-ctx-res-val ctx)))
                                    (let ((sp_411 (c99ds-ws ctx env sp_408)))
                                        (if sp_411
                                            (let ((sv_412 (parse-ctx-res-val ctx)))
                                              (let ((sp_413 (peg-ds:lit1 ctx sp_411 #\{ "{" "'{'")))
                                                  (if sp_413
                                                      (let ((sv_414 (parse-ctx-res-val ctx)))
                                                        (let ((sp_415 (c99ds-ws ctx env sp_413)))
                                                            (if sp_415
                                                                (let ((sv_416 (parse-ctx-res-val ctx)))
                                                                  (let ((sp_417 (let ((opt_419 (c99ds-struct_declaration_list ctx env sp_415)))
                                                                            (if opt_419
                                                                                opt_419
                                                                                (begin (parse-ctx-res-val-set! ctx #f) sp_415)))))
                                                                      (if sp_417
                                                                          (let ((sv_418 (parse-ctx-res-val ctx)))
                                                                            (let ((sp_420 (c99ds-ws ctx env sp_417)))
                                                                                (if sp_420
                                                                                    (let ((sv_421 (parse-ctx-res-val ctx)))
                                                                                      (let ((sp_422 (peg-ds:lit1 ctx sp_420 #\} "}" "'}'")))
                                                                                          (if sp_422
                                                                                              (let ((sv_423 (parse-ctx-res-val ctx)))
                                                                                                (let ((sp_424 (c99ds-ws ctx env sp_422)))
                                                                                                    (if sp_424
                                                                                                        (let ((sv_425 (parse-ctx-res-val ctx)))
                                                                                                          (begin
                                                                                                              (parse-ctx-res-val-set! ctx (list sv_405 sv_407 sv_409 sv_412 sv_414 sv_416 sv_418 sv_421 sv_423 sv_425))
                                                                                                              sp_424))
                                                                                                        #f)))
                                                                                              #f)))
                                                                                    #f)))
                                                                          #f)))
                                                                #f)))
                                                      #f)))
                                            #f)))
                                  #f)))
                        #f)))
              #f))
      (let ((sp_426 (c99ds-struct_or_union ctx env pos)))
          (if sp_426
              (let ((sv_427 (parse-ctx-res-val ctx)))
                (let ((sp_428 (c99ds-ws ctx env sp_426)))
                    (if sp_428
                        (let ((sv_429 (parse-ctx-res-val ctx)))
                          (let ((sp_430 (c99ds-identifier ctx env sp_428)))
                              (if sp_430
                                  (let ((sv_431 (parse-ctx-res-val ctx)))
                                    (let ((sp_432 (c99ds-ws ctx env sp_430)))
                                        (if sp_432
                                            (let ((sv_433 (parse-ctx-res-val ctx)))
                                              (begin
                                                  (parse-ctx-res-val-set! ctx (list sv_427 sv_429 sv_431 sv_433))
                                                  sp_432))
                                            #f)))
                                  #f)))
                        #f)))
              #f)))))
      (if rdec_434
          (c99ds-decorate-rule 'struct_or_union_specifier ctx env pos rdec_434 (parse-ctx-res-val ctx))
          #f)))))

;;; Rule: struct_or_union [bare]
(define (c99ds-struct_or_union ctx env pos)
  (let ((rdec_440 (let ((sp_435 (or
            (peg-ds:lit ctx pos "struct" 6 #\s "'struct'")
            (peg-ds:lit ctx pos "union" 5 #\u "'union'"))))
      (if sp_435
          (let ((sv_436 (parse-ctx-res-val ctx)))
            (let ((sp_437 (let ((pred_439 (c99ds-ident_cont ctx env sp_435)))
                      (if pred_439
                          #f
                          (begin (parse-ctx-res-val-set! ctx #t) sp_435)))))
                (if sp_437
                    (let ((sv_438 (parse-ctx-res-val ctx)))
                      (begin
                          (parse-ctx-res-val-set! ctx (list sv_436 sv_438))
                          sp_437))
                    #f)))
          #f))))
      (if rdec_440
          (c99ds-decorate-rule 'struct_or_union ctx env pos rdec_440 (parse-ctx-res-val ctx))
          #f)))

;;; Rule: struct_declaration_list [memo]
(define (c99ds-struct_declaration_list ctx env pos)
  (peg-ds:rule-memo ctx 'struct_declaration_list pos
    (lambda ()
      (let ((rp1_445 (c99ds-struct_declaration ctx env pos)))
      (if rp1_445
          (let ((rv1_446 (parse-ctx-res-val ctx)))
            (if (<= rp1_445 pos)
                (begin (parse-ctx-res-val-set! ctx (list rv1_446)) rp1_445)
                (let rloop_441 ((rcur_442 rp1_445) (racc_443 (list rv1_446)))
                  (let ((rnext_444 (c99ds-struct_declaration ctx env rcur_442)))
                    (if (and rnext_444 (> rnext_444 rcur_442))
                        (rloop_441 rnext_444 (cons (parse-ctx-res-val ctx) racc_443))
                        (begin (parse-ctx-res-val-set! ctx (reverse racc_443)) rcur_442))))))
          #f)))))

;;; Rule: struct_declaration [memo]
(define (c99ds-struct_declaration ctx env pos)
  (peg-ds:rule-memo ctx 'struct_declaration pos
    (lambda ()
      (let ((rdec_456 (let ((sp_447 (c99ds-specifier_qualifier_list ctx env pos)))
      (if sp_447
          (let ((sv_448 (parse-ctx-res-val ctx)))
            (let ((sp_449 (let ((opt_451 (c99ds-struct_declarator_list ctx env sp_447)))
                      (if opt_451
                          opt_451
                          (begin (parse-ctx-res-val-set! ctx #f) sp_447)))))
                (if sp_449
                    (let ((sv_450 (parse-ctx-res-val ctx)))
                      (let ((sp_452 (peg-ds:lit1 ctx sp_449 #\; ";" "';'")))
                          (if sp_452
                              (let ((sv_453 (parse-ctx-res-val ctx)))
                                (let ((sp_454 (c99ds-ws ctx env sp_452)))
                                    (if sp_454
                                        (let ((sv_455 (parse-ctx-res-val ctx)))
                                          (begin
                                              (parse-ctx-res-val-set! ctx (list sv_448 sv_450 sv_453 sv_455))
                                              sp_454))
                                        #f)))
                              #f)))
                    #f)))
          #f))))
      (if rdec_456
          (c99ds-decorate-rule 'struct_declaration ctx env pos rdec_456 (parse-ctx-res-val ctx))
          #f)))))

;;; Rule: specifier_qualifier_list [memo]
(define (c99ds-specifier_qualifier_list ctx env pos)
  (peg-ds:rule-memo ctx 'specifier_qualifier_list pos
    (lambda ()
      (let ((rdec_521 (or
      (let ((sp_457 (let rloop_459 ((rcur_460 pos) (racc_461 '()))
                (let ((rnext_462 (or
                      (let ((sp_463 (c99ds-type_qualifier ctx env rcur_460)))
                          (if sp_463
                              (let ((sv_464 (parse-ctx-res-val ctx)))
                                (let ((sp_465 (c99ds-ws ctx env sp_463)))
                                    (if sp_465
                                        (let ((sv_466 (parse-ctx-res-val ctx)))
                                          (begin
                                              (parse-ctx-res-val-set! ctx (list sv_464 sv_466))
                                              sp_465))
                                        #f)))
                              #f))
                      (c99ds-gnu_attribute ctx env rcur_460))))
                  (if (and rnext_462 (> rnext_462 rcur_460))
                      (rloop_459 rnext_462 (cons (parse-ctx-res-val ctx) racc_461))
                      (begin (parse-ctx-res-val-set! ctx (reverse racc_461)) rcur_460))))))
          (if sp_457
              (let ((sv_458 (parse-ctx-res-val ctx)))
                (let ((sp_467 (or
                          (let ((sp_469 (c99ds-builtin_type_specifier ctx env sp_457)))
                              (if sp_469
                                  (let ((sv_470 (parse-ctx-res-val ctx)))
                                    (let ((sp_471 (let rloop_473 ((rcur_474 sp_469) (racc_475 '()))
                                              (let ((rnext_476 (let ((sp_477 (c99ds-ws ctx env rcur_474)))
                                                    (if sp_477
                                                        (let ((sv_478 (parse-ctx-res-val ctx)))
                                                          (let ((sp_479 (or
                                                                    (c99ds-type_qualifier ctx env sp_477)
                                                                    (c99ds-builtin_type_specifier ctx env sp_477)
                                                                    (c99ds-gnu_attribute ctx env sp_477))))
                                                              (if sp_479
                                                                  (let ((sv_480 (parse-ctx-res-val ctx)))
                                                                    (begin
                                                                        (parse-ctx-res-val-set! ctx (list sv_478 sv_480))
                                                                        sp_479))
                                                                  #f)))
                                                        #f))))
                                                (if (and rnext_476 (> rnext_476 rcur_474))
                                                    (rloop_473 rnext_476 (cons (parse-ctx-res-val ctx) racc_475))
                                                    (begin (parse-ctx-res-val-set! ctx (reverse racc_475)) rcur_474))))))
                                        (if sp_471
                                            (let ((sv_472 (parse-ctx-res-val ctx)))
                                              (begin
                                                  (parse-ctx-res-val-set! ctx (list sv_470 sv_472))
                                                  sp_471))
                                            #f)))
                                  #f))
                          (let ((sp_481 (or
                                    (c99ds-aggregate_or_enum_specifier ctx env sp_457)
                                    (c99ds-typeof_specifier ctx env sp_457))))
                              (if sp_481
                                  (let ((sv_482 (parse-ctx-res-val ctx)))
                                    (let ((sp_483 (let rloop_485 ((rcur_486 sp_481) (racc_487 '()))
                                              (let ((rnext_488 (let ((sp_489 (c99ds-ws ctx env rcur_486)))
                                                    (if sp_489
                                                        (let ((sv_490 (parse-ctx-res-val ctx)))
                                                          (let ((sp_491 (or
                                                                    (c99ds-type_qualifier ctx env sp_489)
                                                                    (c99ds-gnu_attribute ctx env sp_489))))
                                                              (if sp_491
                                                                  (let ((sv_492 (parse-ctx-res-val ctx)))
                                                                    (begin
                                                                        (parse-ctx-res-val-set! ctx (list sv_490 sv_492))
                                                                        sp_491))
                                                                  #f)))
                                                        #f))))
                                                (if (and rnext_488 (> rnext_488 rcur_486))
                                                    (rloop_485 rnext_488 (cons (parse-ctx-res-val ctx) racc_487))
                                                    (begin (parse-ctx-res-val-set! ctx (reverse racc_487)) rcur_486))))))
                                        (if sp_483
                                            (let ((sv_484 (parse-ctx-res-val ctx)))
                                              (begin
                                                  (parse-ctx-res-val-set! ctx (list sv_482 sv_484))
                                                  sp_483))
                                            #f)))
                                  #f))
                          (let ((sp_493 (c99ds-typedef_name ctx env sp_457)))
                              (if sp_493
                                  (let ((sv_494 (parse-ctx-res-val ctx)))
                                    (let ((sp_495 (let rloop_497 ((rcur_498 sp_493) (racc_499 '()))
                                              (let ((rnext_500 (let ((sp_501 (c99ds-ws ctx env rcur_498)))
                                                    (if sp_501
                                                        (let ((sv_502 (parse-ctx-res-val ctx)))
                                                          (let ((sp_503 (or
                                                                    (c99ds-type_qualifier ctx env sp_501)
                                                                    (c99ds-gnu_attribute ctx env sp_501))))
                                                              (if sp_503
                                                                  (let ((sv_504 (parse-ctx-res-val ctx)))
                                                                    (begin
                                                                        (parse-ctx-res-val-set! ctx (list sv_502 sv_504))
                                                                        sp_503))
                                                                  #f)))
                                                        #f))))
                                                (if (and rnext_500 (> rnext_500 rcur_498))
                                                    (rloop_497 rnext_500 (cons (parse-ctx-res-val ctx) racc_499))
                                                    (begin (parse-ctx-res-val-set! ctx (reverse racc_499)) rcur_498))))))
                                        (if sp_495
                                            (let ((sv_496 (parse-ctx-res-val ctx)))
                                              (begin
                                                  (parse-ctx-res-val-set! ctx (list sv_494 sv_496))
                                                  sp_495))
                                            #f)))
                                  #f)))))
                    (if sp_467
                        (let ((sv_468 (parse-ctx-res-val ctx)))
                          (let ((sp_505 (c99ds-ws ctx env sp_467)))
                              (if sp_505
                                  (let ((sv_506 (parse-ctx-res-val ctx)))
                                    (begin
                                        (parse-ctx-res-val-set! ctx (list sv_458 sv_468 sv_506))
                                        sp_505))
                                  #f)))
                        #f)))
              #f))
      (let ((sp_507 (or
                (c99ds-type_qualifier ctx env pos)
                (c99ds-gnu_attribute ctx env pos))))
          (if sp_507
              (let ((sv_508 (parse-ctx-res-val ctx)))
                (let ((sp_509 (let rloop_511 ((rcur_512 sp_507) (racc_513 '()))
                          (let ((rnext_514 (let ((sp_515 (c99ds-ws ctx env rcur_512)))
                                (if sp_515
                                    (let ((sv_516 (parse-ctx-res-val ctx)))
                                      (let ((sp_517 (or
                                                (c99ds-type_qualifier ctx env sp_515)
                                                (c99ds-gnu_attribute ctx env sp_515))))
                                          (if sp_517
                                              (let ((sv_518 (parse-ctx-res-val ctx)))
                                                (begin
                                                    (parse-ctx-res-val-set! ctx (list sv_516 sv_518))
                                                    sp_517))
                                              #f)))
                                    #f))))
                            (if (and rnext_514 (> rnext_514 rcur_512))
                                (rloop_511 rnext_514 (cons (parse-ctx-res-val ctx) racc_513))
                                (begin (parse-ctx-res-val-set! ctx (reverse racc_513)) rcur_512))))))
                    (if sp_509
                        (let ((sv_510 (parse-ctx-res-val ctx)))
                          (let ((sp_519 (c99ds-ws ctx env sp_509)))
                              (if sp_519
                                  (let ((sv_520 (parse-ctx-res-val ctx)))
                                    (begin
                                        (parse-ctx-res-val-set! ctx (list sv_508 sv_510 sv_520))
                                        sp_519))
                                  #f)))
                        #f)))
              #f)))))
      (if rdec_521
          (c99ds-decorate-rule 'specifier_qualifier_list ctx env pos rdec_521 (parse-ctx-res-val ctx))
          #f)))))

;;; Rule: struct_declarator_list [memo]
(define (c99ds-struct_declarator_list ctx env pos)
  (peg-ds:rule-memo ctx 'struct_declarator_list pos
    (lambda ()
      (let ((rdec_538 (let ((sp_522 (let ((np_524 (c99ds-struct_declarator ctx env pos)))
            (if np_524
                (begin
                  (parse-ctx-res-val-set! ctx (cons 'first (parse-ctx-res-val ctx)))
                  np_524)
                #f))))
      (if sp_522
          (let ((sv_523 (parse-ctx-res-val ctx)))
            (let ((sp_525 (let ((np_527 (let rloop_528 ((rcur_529 sp_522) (racc_530 '()))
                            (let ((rnext_531 (let ((sp_532 (peg-ds:lit1 ctx rcur_529 #\, "," "','")))
                                  (if sp_532
                                      (let ((sv_533 (parse-ctx-res-val ctx)))
                                        (let ((sp_534 (c99ds-ws ctx env sp_532)))
                                            (if sp_534
                                                (let ((sv_535 (parse-ctx-res-val ctx)))
                                                  (let ((sp_536 (c99ds-struct_declarator ctx env sp_534)))
                                                      (if sp_536
                                                          (let ((sv_537 (parse-ctx-res-val ctx)))
                                                            (begin
                                                                (parse-ctx-res-val-set! ctx (list sv_533 sv_535 sv_537))
                                                                sp_536))
                                                          #f)))
                                                #f)))
                                      #f))))
                              (if (and rnext_531 (> rnext_531 rcur_529))
                                  (rloop_528 rnext_531 (cons (parse-ctx-res-val ctx) racc_530))
                                  (begin (parse-ctx-res-val-set! ctx (reverse racc_530)) rcur_529))))))
                      (if np_527
                          (begin
                            (parse-ctx-res-val-set! ctx (cons 'rest (parse-ctx-res-val ctx)))
                            np_527)
                          #f))))
                (if sp_525
                    (let ((sv_526 (parse-ctx-res-val ctx)))
                      (begin
                          (parse-ctx-res-val-set! ctx (list sv_523 sv_526))
                          sp_525))
                    #f)))
          #f))))
      (if rdec_538
          (c99ds-decorate-rule 'struct_declarator_list ctx env pos rdec_538 (parse-ctx-res-val ctx))
          #f)))))

;;; Rule: struct_declarator [memo]
(define (c99ds-struct_declarator ctx env pos)
  (peg-ds:rule-memo ctx 'struct_declarator pos
    (lambda ()
      (let ((rdec_562 (or
      (let ((sp_539 (let ((opt_541 (c99ds-declarator ctx env pos)))
                (if opt_541
                    opt_541
                    (begin (parse-ctx-res-val-set! ctx #f) pos)))))
          (if sp_539
              (let ((sv_540 (parse-ctx-res-val ctx)))
                (let ((sp_542 (peg-ds:lit1 ctx sp_539 #\: ":" "':'")))
                    (if sp_542
                        (let ((sv_543 (parse-ctx-res-val ctx)))
                          (let ((sp_544 (c99ds-ws ctx env sp_542)))
                              (if sp_544
                                  (let ((sv_545 (parse-ctx-res-val ctx)))
                                    (let ((sp_546 (c99ds-constant_expr ctx env sp_544)))
                                        (if sp_546
                                            (let ((sv_547 (parse-ctx-res-val ctx)))
                                              (let ((sp_548 (let rloop_550 ((rcur_551 sp_546) (racc_552 '()))
                                                        (let ((rnext_553 (c99ds-gnu_attribute ctx env rcur_551)))
                                                          (if (and rnext_553 (> rnext_553 rcur_551))
                                                              (rloop_550 rnext_553 (cons (parse-ctx-res-val ctx) racc_552))
                                                              (begin (parse-ctx-res-val-set! ctx (reverse racc_552)) rcur_551))))))
                                                  (if sp_548
                                                      (let ((sv_549 (parse-ctx-res-val ctx)))
                                                        (begin
                                                            (parse-ctx-res-val-set! ctx (list sv_540 sv_543 sv_545 sv_547 sv_549))
                                                            sp_548))
                                                      #f)))
                                            #f)))
                                  #f)))
                        #f)))
              #f))
      (let ((sp_554 (c99ds-declarator ctx env pos)))
          (if sp_554
              (let ((sv_555 (parse-ctx-res-val ctx)))
                (let ((sp_556 (let rloop_558 ((rcur_559 sp_554) (racc_560 '()))
                          (let ((rnext_561 (c99ds-gnu_attribute ctx env rcur_559)))
                            (if (and rnext_561 (> rnext_561 rcur_559))
                                (rloop_558 rnext_561 (cons (parse-ctx-res-val ctx) racc_560))
                                (begin (parse-ctx-res-val-set! ctx (reverse racc_560)) rcur_559))))))
                    (if sp_556
                        (let ((sv_557 (parse-ctx-res-val ctx)))
                          (begin
                              (parse-ctx-res-val-set! ctx (list sv_555 sv_557))
                              sp_556))
                        #f)))
              #f)))))
      (if rdec_562
          (c99ds-decorate-rule 'struct_declarator ctx env pos rdec_562 (parse-ctx-res-val ctx))
          #f)))))

;;; Rule: enum_specifier [memo]
(define (c99ds-enum_specifier ctx env pos)
  (peg-ds:rule-memo ctx 'enum_specifier pos
    (lambda ()
      (let ((rdec_603 (or
      (let ((sp_563 (peg-ds:lit ctx pos "enum" 4 #\e "'enum'")))
          (if sp_563
              (let ((sv_564 (parse-ctx-res-val ctx)))
                (let ((sp_565 (let ((pred_567 (c99ds-ident_cont ctx env sp_563)))
                          (if pred_567
                              #f
                              (begin (parse-ctx-res-val-set! ctx #t) sp_563)))))
                    (if sp_565
                        (let ((sv_566 (parse-ctx-res-val ctx)))
                          (let ((sp_568 (c99ds-ws ctx env sp_565)))
                              (if sp_568
                                  (let ((sv_569 (parse-ctx-res-val ctx)))
                                    (let ((sp_570 (let ((opt_572 (c99ds-identifier ctx env sp_568)))
                                              (if opt_572
                                                  opt_572
                                                  (begin (parse-ctx-res-val-set! ctx #f) sp_568)))))
                                        (if sp_570
                                            (let ((sv_571 (parse-ctx-res-val ctx)))
                                              (let ((sp_573 (c99ds-ws ctx env sp_570)))
                                                  (if sp_573
                                                      (let ((sv_574 (parse-ctx-res-val ctx)))
                                                        (let ((sp_575 (peg-ds:lit1 ctx sp_573 #\{ "{" "'{'")))
                                                            (if sp_575
                                                                (let ((sv_576 (parse-ctx-res-val ctx)))
                                                                  (let ((sp_577 (c99ds-ws ctx env sp_575)))
                                                                      (if sp_577
                                                                          (let ((sv_578 (parse-ctx-res-val ctx)))
                                                                            (let ((sp_579 (c99ds-enumerator_list ctx env sp_577)))
                                                                                (if sp_579
                                                                                    (let ((sv_580 (parse-ctx-res-val ctx)))
                                                                                      (let ((sp_581 (let ((opt_583 (let ((sp_584 (peg-ds:lit1 ctx sp_579 #\, "," "','")))
                                                                                                      (if sp_584
                                                                                                          (let ((sv_585 (parse-ctx-res-val ctx)))
                                                                                                            (let ((sp_586 (c99ds-ws ctx env sp_584)))
                                                                                                                (if sp_586
                                                                                                                    (let ((sv_587 (parse-ctx-res-val ctx)))
                                                                                                                      (begin
                                                                                                                          (parse-ctx-res-val-set! ctx (list sv_585 sv_587))
                                                                                                                          sp_586))
                                                                                                                    #f)))
                                                                                                          #f))))
                                                                                                (if opt_583
                                                                                                    opt_583
                                                                                                    (begin (parse-ctx-res-val-set! ctx #f) sp_579)))))
                                                                                          (if sp_581
                                                                                              (let ((sv_582 (parse-ctx-res-val ctx)))
                                                                                                (let ((sp_588 (peg-ds:lit1 ctx sp_581 #\} "}" "'}'")))
                                                                                                    (if sp_588
                                                                                                        (let ((sv_589 (parse-ctx-res-val ctx)))
                                                                                                          (let ((sp_590 (c99ds-ws ctx env sp_588)))
                                                                                                              (if sp_590
                                                                                                                  (let ((sv_591 (parse-ctx-res-val ctx)))
                                                                                                                    (begin
                                                                                                                        (parse-ctx-res-val-set! ctx (list sv_564 sv_566 sv_569 sv_571 sv_574 sv_576 sv_578 sv_580 sv_582 sv_589 sv_591))
                                                                                                                        sp_590))
                                                                                                                  #f)))
                                                                                                        #f)))
                                                                                              #f)))
                                                                                    #f)))
                                                                          #f)))
                                                                #f)))
                                                      #f)))
                                            #f)))
                                  #f)))
                        #f)))
              #f))
      (let ((sp_592 (peg-ds:lit ctx pos "enum" 4 #\e "'enum'")))
          (if sp_592
              (let ((sv_593 (parse-ctx-res-val ctx)))
                (let ((sp_594 (let ((pred_596 (c99ds-ident_cont ctx env sp_592)))
                          (if pred_596
                              #f
                              (begin (parse-ctx-res-val-set! ctx #t) sp_592)))))
                    (if sp_594
                        (let ((sv_595 (parse-ctx-res-val ctx)))
                          (let ((sp_597 (c99ds-ws ctx env sp_594)))
                              (if sp_597
                                  (let ((sv_598 (parse-ctx-res-val ctx)))
                                    (let ((sp_599 (c99ds-identifier ctx env sp_597)))
                                        (if sp_599
                                            (let ((sv_600 (parse-ctx-res-val ctx)))
                                              (let ((sp_601 (c99ds-ws ctx env sp_599)))
                                                  (if sp_601
                                                      (let ((sv_602 (parse-ctx-res-val ctx)))
                                                        (begin
                                                            (parse-ctx-res-val-set! ctx (list sv_593 sv_595 sv_598 sv_600 sv_602))
                                                            sp_601))
                                                      #f)))
                                            #f)))
                                  #f)))
                        #f)))
              #f)))))
      (if rdec_603
          (c99ds-decorate-rule 'enum_specifier ctx env pos rdec_603 (parse-ctx-res-val ctx))
          #f)))))

;;; Rule: enumerator_list [memo]
(define (c99ds-enumerator_list ctx env pos)
  (peg-ds:rule-memo ctx 'enumerator_list pos
    (lambda ()
      (let ((rdec_623 (let ((sp_604 (let ((np_606 (c99ds-enumerator ctx env pos)))
            (if np_606
                (begin
                  (parse-ctx-res-val-set! ctx (cons 'first (parse-ctx-res-val ctx)))
                  np_606)
                #f))))
      (if sp_604
          (let ((sv_605 (parse-ctx-res-val ctx)))
            (let ((sp_607 (let ((np_609 (let rloop_610 ((rcur_611 sp_604) (racc_612 '()))
                            (let ((rnext_613 (let ((sp_614 (peg-ds:lit1 ctx rcur_611 #\, "," "','")))
                                  (if sp_614
                                      (let ((sv_615 (parse-ctx-res-val ctx)))
                                        (let ((sp_616 (c99ds-ws ctx env sp_614)))
                                            (if sp_616
                                                (let ((sv_617 (parse-ctx-res-val ctx)))
                                                  (let ((sp_618 (let ((pred_620 (peg-ds:lit1 ctx sp_616 #\} "}" "'}'")))
                                                            (if pred_620
                                                                #f
                                                                (begin (parse-ctx-res-val-set! ctx #t) sp_616)))))
                                                      (if sp_618
                                                          (let ((sv_619 (parse-ctx-res-val ctx)))
                                                            (let ((sp_621 (c99ds-enumerator ctx env sp_618)))
                                                                (if sp_621
                                                                    (let ((sv_622 (parse-ctx-res-val ctx)))
                                                                      (begin
                                                                          (parse-ctx-res-val-set! ctx (list sv_615 sv_617 sv_619 sv_622))
                                                                          sp_621))
                                                                    #f)))
                                                          #f)))
                                                #f)))
                                      #f))))
                              (if (and rnext_613 (> rnext_613 rcur_611))
                                  (rloop_610 rnext_613 (cons (parse-ctx-res-val ctx) racc_612))
                                  (begin (parse-ctx-res-val-set! ctx (reverse racc_612)) rcur_611))))))
                      (if np_609
                          (begin
                            (parse-ctx-res-val-set! ctx (cons 'rest (parse-ctx-res-val ctx)))
                            np_609)
                          #f))))
                (if sp_607
                    (let ((sv_608 (parse-ctx-res-val ctx)))
                      (begin
                          (parse-ctx-res-val-set! ctx (list sv_605 sv_608))
                          sp_607))
                    #f)))
          #f))))
      (if rdec_623
          (c99ds-decorate-rule 'enumerator_list ctx env pos rdec_623 (parse-ctx-res-val ctx))
          #f)))))

;;; Rule: enumerator [memo]
(define (c99ds-enumerator ctx env pos)
  (peg-ds:rule-memo ctx 'enumerator pos
    (lambda ()
      (let ((rdec_635 (let ((sp_624 (c99ds-enumeration_constant ctx env pos)))
      (if sp_624
          (let ((sv_625 (parse-ctx-res-val ctx)))
            (let ((sp_626 (let ((opt_628 (let ((sp_629 (peg-ds:lit1 ctx sp_624 #\= "=" "'='")))
                            (if sp_629
                                (let ((sv_630 (parse-ctx-res-val ctx)))
                                  (let ((sp_631 (c99ds-ws ctx env sp_629)))
                                      (if sp_631
                                          (let ((sv_632 (parse-ctx-res-val ctx)))
                                            (let ((sp_633 (c99ds-constant_expr ctx env sp_631)))
                                                (if sp_633
                                                    (let ((sv_634 (parse-ctx-res-val ctx)))
                                                      (begin
                                                          (parse-ctx-res-val-set! ctx (list sv_630 sv_632 sv_634))
                                                          sp_633))
                                                    #f)))
                                          #f)))
                                #f))))
                      (if opt_628
                          opt_628
                          (begin (parse-ctx-res-val-set! ctx #f) sp_624)))))
                (if sp_626
                    (let ((sv_627 (parse-ctx-res-val ctx)))
                      (begin
                          (parse-ctx-res-val-set! ctx (list sv_625 sv_627))
                          sp_626))
                    #f)))
          #f))))
      (if rdec_635
          (c99ds-decorate-rule 'enumerator ctx env pos rdec_635 (parse-ctx-res-val ctx))
          #f)))))

;;; Rule: enumeration_constant [bare]
(define (c99ds-enumeration_constant ctx env pos)
  (let ((sp_636 (c99ds-identifier ctx env pos)))
      (if sp_636
          (let ((sv_637 (parse-ctx-res-val ctx)))
            (let ((sp_638 (c99ds-ws ctx env sp_636)))
                (if sp_638
                    (let ((sv_639 (parse-ctx-res-val ctx)))
                      (begin
                          (parse-ctx-res-val-set! ctx (list sv_637 sv_639))
                          sp_638))
                    #f)))
          #f)))

;;; Rule: typedef_name [bare]
(define (c99ds-typedef_name ctx env pos)
  (let ((rdec_640 (c99ds-identifier ctx env pos)))
      (if rdec_640
          (c99ds-decorate-rule 'typedef_name ctx env pos rdec_640 (parse-ctx-res-val ctx))
          #f)))

;;; Rule: declarator [lr]
(define (c99ds-declarator ctx env pos)
  (peg-ds:rule-lr ctx 'declarator pos
    (lambda ()
      (let ((rdec_646 (let ((sp_641 (let ((opt_643 (c99ds-pointer ctx env pos)))
            (if opt_643
                opt_643
                (begin (parse-ctx-res-val-set! ctx #f) pos)))))
      (if sp_641
          (let ((sv_642 (parse-ctx-res-val ctx)))
            (let ((sp_644 (c99ds-direct_declarator ctx env sp_641)))
                (if sp_644
                    (let ((sv_645 (parse-ctx-res-val ctx)))
                      (begin
                          (parse-ctx-res-val-set! ctx (list sv_642 sv_645))
                          sp_644))
                    #f)))
          #f))))
      (if rdec_646
          (c99ds-decorate-rule 'declarator ctx env pos rdec_646 (parse-ctx-res-val ctx))
          #f)))))

;;; Rule: direct_declarator [lr]
(define (c99ds-direct_declarator ctx env pos)
  (peg-ds:rule-lr ctx 'direct_declarator pos
    (lambda ()
      (let ((rdec_762 (or
      (let ((sp_647 (c99ds-direct_declarator ctx env pos)))
          (if sp_647
              (let ((sv_648 (parse-ctx-res-val ctx)))
                (let ((sp_649 (peg-ds:lit1 ctx sp_647 #\[ "[" "'['")))
                    (if sp_649
                        (let ((sv_650 (parse-ctx-res-val ctx)))
                          (let ((sp_651 (c99ds-ws ctx env sp_649)))
                              (if sp_651
                                  (let ((sv_652 (parse-ctx-res-val ctx)))
                                    (let ((sp_653 (peg-ds:lit ctx sp_651 "static" 6 #\s "'static'")))
                                        (if sp_653
                                            (let ((sv_654 (parse-ctx-res-val ctx)))
                                              (let ((sp_655 (let ((pred_657 (c99ds-ident_cont ctx env sp_653)))
                                                        (if pred_657
                                                            #f
                                                            (begin (parse-ctx-res-val-set! ctx #t) sp_653)))))
                                                  (if sp_655
                                                      (let ((sv_656 (parse-ctx-res-val ctx)))
                                                        (let ((sp_658 (c99ds-ws ctx env sp_655)))
                                                            (if sp_658
                                                                (let ((sv_659 (parse-ctx-res-val ctx)))
                                                                  (let ((sp_660 (let ((opt_662 (c99ds-type_qualifier_list ctx env sp_658)))
                                                                            (if opt_662
                                                                                opt_662
                                                                                (begin (parse-ctx-res-val-set! ctx #f) sp_658)))))
                                                                      (if sp_660
                                                                          (let ((sv_661 (parse-ctx-res-val ctx)))
                                                                            (let ((sp_663 (c99ds-assignment_expr ctx env sp_660)))
                                                                                (if sp_663
                                                                                    (let ((sv_664 (parse-ctx-res-val ctx)))
                                                                                      (let ((sp_665 (peg-ds:lit1 ctx sp_663 #\] "]" "']'")))
                                                                                          (if sp_665
                                                                                              (let ((sv_666 (parse-ctx-res-val ctx)))
                                                                                                (let ((sp_667 (c99ds-ws ctx env sp_665)))
                                                                                                    (if sp_667
                                                                                                        (let ((sv_668 (parse-ctx-res-val ctx)))
                                                                                                          (begin
                                                                                                              (parse-ctx-res-val-set! ctx (list sv_648 sv_650 sv_652 sv_654 sv_656 sv_659 sv_661 sv_664 sv_666 sv_668))
                                                                                                              sp_667))
                                                                                                        #f)))
                                                                                              #f)))
                                                                                    #f)))
                                                                          #f)))
                                                                #f)))
                                                      #f)))
                                            #f)))
                                  #f)))
                        #f)))
              #f))
      (let ((sp_669 (c99ds-direct_declarator ctx env pos)))
          (if sp_669
              (let ((sv_670 (parse-ctx-res-val ctx)))
                (let ((sp_671 (peg-ds:lit1 ctx sp_669 #\[ "[" "'['")))
                    (if sp_671
                        (let ((sv_672 (parse-ctx-res-val ctx)))
                          (let ((sp_673 (c99ds-ws ctx env sp_671)))
                              (if sp_673
                                  (let ((sv_674 (parse-ctx-res-val ctx)))
                                    (let ((sp_675 (c99ds-type_qualifier_list ctx env sp_673)))
                                        (if sp_675
                                            (let ((sv_676 (parse-ctx-res-val ctx)))
                                              (let ((sp_677 (peg-ds:lit ctx sp_675 "static" 6 #\s "'static'")))
                                                  (if sp_677
                                                      (let ((sv_678 (parse-ctx-res-val ctx)))
                                                        (let ((sp_679 (let ((pred_681 (c99ds-ident_cont ctx env sp_677)))
                                                                  (if pred_681
                                                                      #f
                                                                      (begin (parse-ctx-res-val-set! ctx #t) sp_677)))))
                                                            (if sp_679
                                                                (let ((sv_680 (parse-ctx-res-val ctx)))
                                                                  (let ((sp_682 (c99ds-ws ctx env sp_679)))
                                                                      (if sp_682
                                                                          (let ((sv_683 (parse-ctx-res-val ctx)))
                                                                            (let ((sp_684 (c99ds-assignment_expr ctx env sp_682)))
                                                                                (if sp_684
                                                                                    (let ((sv_685 (parse-ctx-res-val ctx)))
                                                                                      (let ((sp_686 (peg-ds:lit1 ctx sp_684 #\] "]" "']'")))
                                                                                          (if sp_686
                                                                                              (let ((sv_687 (parse-ctx-res-val ctx)))
                                                                                                (let ((sp_688 (c99ds-ws ctx env sp_686)))
                                                                                                    (if sp_688
                                                                                                        (let ((sv_689 (parse-ctx-res-val ctx)))
                                                                                                          (begin
                                                                                                              (parse-ctx-res-val-set! ctx (list sv_670 sv_672 sv_674 sv_676 sv_678 sv_680 sv_683 sv_685 sv_687 sv_689))
                                                                                                              sp_688))
                                                                                                        #f)))
                                                                                              #f)))
                                                                                    #f)))
                                                                          #f)))
                                                                #f)))
                                                      #f)))
                                            #f)))
                                  #f)))
                        #f)))
              #f))
      (let ((sp_690 (c99ds-direct_declarator ctx env pos)))
          (if sp_690
              (let ((sv_691 (parse-ctx-res-val ctx)))
                (let ((sp_692 (peg-ds:lit1 ctx sp_690 #\[ "[" "'['")))
                    (if sp_692
                        (let ((sv_693 (parse-ctx-res-val ctx)))
                          (let ((sp_694 (c99ds-ws ctx env sp_692)))
                              (if sp_694
                                  (let ((sv_695 (parse-ctx-res-val ctx)))
                                    (let ((sp_696 (let ((opt_698 (c99ds-type_qualifier_list ctx env sp_694)))
                                              (if opt_698
                                                  opt_698
                                                  (begin (parse-ctx-res-val-set! ctx #f) sp_694)))))
                                        (if sp_696
                                            (let ((sv_697 (parse-ctx-res-val ctx)))
                                              (let ((sp_699 (peg-ds:lit1 ctx sp_696 #\* "*" "'*'")))
                                                  (if sp_699
                                                      (let ((sv_700 (parse-ctx-res-val ctx)))
                                                        (let ((sp_701 (c99ds-ws ctx env sp_699)))
                                                            (if sp_701
                                                                (let ((sv_702 (parse-ctx-res-val ctx)))
                                                                  (let ((sp_703 (peg-ds:lit1 ctx sp_701 #\] "]" "']'")))
                                                                      (if sp_703
                                                                          (let ((sv_704 (parse-ctx-res-val ctx)))
                                                                            (let ((sp_705 (c99ds-ws ctx env sp_703)))
                                                                                (if sp_705
                                                                                    (let ((sv_706 (parse-ctx-res-val ctx)))
                                                                                      (begin
                                                                                          (parse-ctx-res-val-set! ctx (list sv_691 sv_693 sv_695 sv_697 sv_700 sv_702 sv_704 sv_706))
                                                                                          sp_705))
                                                                                    #f)))
                                                                          #f)))
                                                                #f)))
                                                      #f)))
                                            #f)))
                                  #f)))
                        #f)))
              #f))
      (let ((sp_707 (c99ds-direct_declarator ctx env pos)))
          (if sp_707
              (let ((sv_708 (parse-ctx-res-val ctx)))
                (let ((sp_709 (peg-ds:lit1 ctx sp_707 #\[ "[" "'['")))
                    (if sp_709
                        (let ((sv_710 (parse-ctx-res-val ctx)))
                          (let ((sp_711 (c99ds-ws ctx env sp_709)))
                              (if sp_711
                                  (let ((sv_712 (parse-ctx-res-val ctx)))
                                    (let ((sp_713 (let ((opt_715 (c99ds-type_qualifier_list ctx env sp_711)))
                                              (if opt_715
                                                  opt_715
                                                  (begin (parse-ctx-res-val-set! ctx #f) sp_711)))))
                                        (if sp_713
                                            (let ((sv_714 (parse-ctx-res-val ctx)))
                                              (let ((sp_716 (let ((opt_718 (c99ds-assignment_expr ctx env sp_713)))
                                                        (if opt_718
                                                            opt_718
                                                            (begin (parse-ctx-res-val-set! ctx #f) sp_713)))))
                                                  (if sp_716
                                                      (let ((sv_717 (parse-ctx-res-val ctx)))
                                                        (let ((sp_719 (peg-ds:lit1 ctx sp_716 #\] "]" "']'")))
                                                            (if sp_719
                                                                (let ((sv_720 (parse-ctx-res-val ctx)))
                                                                  (let ((sp_721 (c99ds-ws ctx env sp_719)))
                                                                      (if sp_721
                                                                          (let ((sv_722 (parse-ctx-res-val ctx)))
                                                                            (begin
                                                                                (parse-ctx-res-val-set! ctx (list sv_708 sv_710 sv_712 sv_714 sv_717 sv_720 sv_722))
                                                                                sp_721))
                                                                          #f)))
                                                                #f)))
                                                      #f)))
                                            #f)))
                                  #f)))
                        #f)))
              #f))
      (let ((sp_723 (c99ds-direct_declarator ctx env pos)))
          (if sp_723
              (let ((sv_724 (parse-ctx-res-val ctx)))
                (let ((sp_725 (peg-ds:lit1 ctx sp_723 #\( "(" "'('")))
                    (if sp_725
                        (let ((sv_726 (parse-ctx-res-val ctx)))
                          (let ((sp_727 (c99ds-ws ctx env sp_725)))
                              (if sp_727
                                  (let ((sv_728 (parse-ctx-res-val ctx)))
                                    (let ((sp_729 (c99ds-parameter_type_list ctx env sp_727)))
                                        (if sp_729
                                            (let ((sv_730 (parse-ctx-res-val ctx)))
                                              (let ((sp_731 (peg-ds:lit1 ctx sp_729 #\) ")" "')'")))
                                                  (if sp_731
                                                      (let ((sv_732 (parse-ctx-res-val ctx)))
                                                        (let ((sp_733 (c99ds-ws ctx env sp_731)))
                                                            (if sp_733
                                                                (let ((sv_734 (parse-ctx-res-val ctx)))
                                                                  (begin
                                                                      (parse-ctx-res-val-set! ctx (list sv_724 sv_726 sv_728 sv_730 sv_732 sv_734))
                                                                      sp_733))
                                                                #f)))
                                                      #f)))
                                            #f)))
                                  #f)))
                        #f)))
              #f))
      (let ((sp_735 (c99ds-direct_declarator ctx env pos)))
          (if sp_735
              (let ((sv_736 (parse-ctx-res-val ctx)))
                (let ((sp_737 (peg-ds:lit1 ctx sp_735 #\( "(" "'('")))
                    (if sp_737
                        (let ((sv_738 (parse-ctx-res-val ctx)))
                          (let ((sp_739 (c99ds-ws ctx env sp_737)))
                              (if sp_739
                                  (let ((sv_740 (parse-ctx-res-val ctx)))
                                    (let ((sp_741 (let ((opt_743 (c99ds-identifier_list ctx env sp_739)))
                                              (if opt_743
                                                  opt_743
                                                  (begin (parse-ctx-res-val-set! ctx #f) sp_739)))))
                                        (if sp_741
                                            (let ((sv_742 (parse-ctx-res-val ctx)))
                                              (let ((sp_744 (peg-ds:lit1 ctx sp_741 #\) ")" "')'")))
                                                  (if sp_744
                                                      (let ((sv_745 (parse-ctx-res-val ctx)))
                                                        (let ((sp_746 (c99ds-ws ctx env sp_744)))
                                                            (if sp_746
                                                                (let ((sv_747 (parse-ctx-res-val ctx)))
                                                                  (begin
                                                                      (parse-ctx-res-val-set! ctx (list sv_736 sv_738 sv_740 sv_742 sv_745 sv_747))
                                                                      sp_746))
                                                                #f)))
                                                      #f)))
                                            #f)))
                                  #f)))
                        #f)))
              #f))
      (let ((sp_748 (c99ds-identifier ctx env pos)))
          (if sp_748
              (let ((sv_749 (parse-ctx-res-val ctx)))
                (let ((sp_750 (c99ds-ws ctx env sp_748)))
                    (if sp_750
                        (let ((sv_751 (parse-ctx-res-val ctx)))
                          (begin
                              (parse-ctx-res-val-set! ctx (list sv_749 sv_751))
                              sp_750))
                        #f)))
              #f))
      (let ((sp_752 (peg-ds:lit1 ctx pos #\( "(" "'('")))
          (if sp_752
              (let ((sv_753 (parse-ctx-res-val ctx)))
                (let ((sp_754 (c99ds-ws ctx env sp_752)))
                    (if sp_754
                        (let ((sv_755 (parse-ctx-res-val ctx)))
                          (let ((sp_756 (c99ds-declarator ctx env sp_754)))
                              (if sp_756
                                  (let ((sv_757 (parse-ctx-res-val ctx)))
                                    (let ((sp_758 (peg-ds:lit1 ctx sp_756 #\) ")" "')'")))
                                        (if sp_758
                                            (let ((sv_759 (parse-ctx-res-val ctx)))
                                              (let ((sp_760 (c99ds-ws ctx env sp_758)))
                                                  (if sp_760
                                                      (let ((sv_761 (parse-ctx-res-val ctx)))
                                                        (begin
                                                            (parse-ctx-res-val-set! ctx (list sv_753 sv_755 sv_757 sv_759 sv_761))
                                                            sp_760))
                                                      #f)))
                                            #f)))
                                  #f)))
                        #f)))
              #f)))))
      (if rdec_762
          (c99ds-decorate-rule 'direct_declarator ctx env pos rdec_762 (parse-ctx-res-val ctx))
          #f)))))

;;; Rule: pointer [memo]
(define (c99ds-pointer ctx env pos)
  (peg-ds:rule-memo ctx 'pointer pos
    (lambda ()
      (let ((rdec_783 (let ((rp1_767 (let ((sp_769 (peg-ds:lit1 ctx pos #\* "*" "'*'")))
            (if sp_769
                (let ((sv_770 (parse-ctx-res-val ctx)))
                  (let ((sp_771 (c99ds-ws ctx env sp_769)))
                      (if sp_771
                          (let ((sv_772 (parse-ctx-res-val ctx)))
                            (let ((sp_773 (let ((opt_775 (c99ds-type_qualifier_list ctx env sp_771)))
                                      (if opt_775
                                          opt_775
                                          (begin (parse-ctx-res-val-set! ctx #f) sp_771)))))
                                (if sp_773
                                    (let ((sv_774 (parse-ctx-res-val ctx)))
                                      (begin
                                          (parse-ctx-res-val-set! ctx (list sv_770 sv_772 sv_774))
                                          sp_773))
                                    #f)))
                          #f)))
                #f))))
      (if rp1_767
          (let ((rv1_768 (parse-ctx-res-val ctx)))
            (if (<= rp1_767 pos)
                (begin (parse-ctx-res-val-set! ctx (list rv1_768)) rp1_767)
                (let rloop_763 ((rcur_764 rp1_767) (racc_765 (list rv1_768)))
                  (let ((rnext_766 (let ((sp_776 (peg-ds:lit1 ctx rcur_764 #\* "*" "'*'")))
                    (if sp_776
                        (let ((sv_777 (parse-ctx-res-val ctx)))
                          (let ((sp_778 (c99ds-ws ctx env sp_776)))
                              (if sp_778
                                  (let ((sv_779 (parse-ctx-res-val ctx)))
                                    (let ((sp_780 (let ((opt_782 (c99ds-type_qualifier_list ctx env sp_778)))
                                              (if opt_782
                                                  opt_782
                                                  (begin (parse-ctx-res-val-set! ctx #f) sp_778)))))
                                        (if sp_780
                                            (let ((sv_781 (parse-ctx-res-val ctx)))
                                              (begin
                                                  (parse-ctx-res-val-set! ctx (list sv_777 sv_779 sv_781))
                                                  sp_780))
                                            #f)))
                                  #f)))
                        #f))))
                    (if (and rnext_766 (> rnext_766 rcur_764))
                        (rloop_763 rnext_766 (cons (parse-ctx-res-val ctx) racc_765))
                        (begin (parse-ctx-res-val-set! ctx (reverse racc_765)) rcur_764))))))
          #f))))
      (if rdec_783
          (c99ds-decorate-rule 'pointer ctx env pos rdec_783 (parse-ctx-res-val ctx))
          #f)))))

;;; Rule: type_qualifier_list [bare]
(define (c99ds-type_qualifier_list ctx env pos)
  (let ((rp1_788 (let ((sp_790 (c99ds-type_qualifier ctx env pos)))
            (if sp_790
                (let ((sv_791 (parse-ctx-res-val ctx)))
                  (let ((sp_792 (c99ds-ws ctx env sp_790)))
                      (if sp_792
                          (let ((sv_793 (parse-ctx-res-val ctx)))
                            (begin
                                (parse-ctx-res-val-set! ctx (list sv_791 sv_793))
                                sp_792))
                          #f)))
                #f))))
      (if rp1_788
          (let ((rv1_789 (parse-ctx-res-val ctx)))
            (if (<= rp1_788 pos)
                (begin (parse-ctx-res-val-set! ctx (list rv1_789)) rp1_788)
                (let rloop_784 ((rcur_785 rp1_788) (racc_786 (list rv1_789)))
                  (let ((rnext_787 (let ((sp_794 (c99ds-type_qualifier ctx env rcur_785)))
                    (if sp_794
                        (let ((sv_795 (parse-ctx-res-val ctx)))
                          (let ((sp_796 (c99ds-ws ctx env sp_794)))
                              (if sp_796
                                  (let ((sv_797 (parse-ctx-res-val ctx)))
                                    (begin
                                        (parse-ctx-res-val-set! ctx (list sv_795 sv_797))
                                        sp_796))
                                  #f)))
                        #f))))
                    (if (and rnext_787 (> rnext_787 rcur_785))
                        (rloop_784 rnext_787 (cons (parse-ctx-res-val ctx) racc_786))
                        (begin (parse-ctx-res-val-set! ctx (reverse racc_786)) rcur_785))))))
          #f)))

;;; Rule: parameter_type_list [memo]
(define (c99ds-parameter_type_list ctx env pos)
  (peg-ds:rule-memo ctx 'parameter_type_list pos
    (lambda ()
      (let ((rdec_811 (let ((sp_798 (c99ds-parameter_list ctx env pos)))
      (if sp_798
          (let ((sv_799 (parse-ctx-res-val ctx)))
            (let ((sp_800 (let ((opt_802 (let ((sp_803 (peg-ds:lit1 ctx sp_798 #\, "," "','")))
                            (if sp_803
                                (let ((sv_804 (parse-ctx-res-val ctx)))
                                  (let ((sp_805 (c99ds-ws ctx env sp_803)))
                                      (if sp_805
                                          (let ((sv_806 (parse-ctx-res-val ctx)))
                                            (let ((sp_807 (peg-ds:lit ctx sp_805 "..." 3 #\. "'...'")))
                                                (if sp_807
                                                    (let ((sv_808 (parse-ctx-res-val ctx)))
                                                      (let ((sp_809 (c99ds-ws ctx env sp_807)))
                                                          (if sp_809
                                                              (let ((sv_810 (parse-ctx-res-val ctx)))
                                                                (begin
                                                                    (parse-ctx-res-val-set! ctx (list sv_804 sv_806 sv_808 sv_810))
                                                                    sp_809))
                                                              #f)))
                                                    #f)))
                                          #f)))
                                #f))))
                      (if opt_802
                          opt_802
                          (begin (parse-ctx-res-val-set! ctx #f) sp_798)))))
                (if sp_800
                    (let ((sv_801 (parse-ctx-res-val ctx)))
                      (begin
                          (parse-ctx-res-val-set! ctx (list sv_799 sv_801))
                          sp_800))
                    #f)))
          #f))))
      (if rdec_811
          (c99ds-decorate-rule 'parameter_type_list ctx env pos rdec_811 (parse-ctx-res-val ctx))
          #f)))))

;;; Rule: parameter_list [memo]
(define (c99ds-parameter_list ctx env pos)
  (peg-ds:rule-memo ctx 'parameter_list pos
    (lambda ()
      (let ((rdec_831 (let ((sp_812 (let ((np_814 (c99ds-parameter_declaration ctx env pos)))
            (if np_814
                (begin
                  (parse-ctx-res-val-set! ctx (cons 'first (parse-ctx-res-val ctx)))
                  np_814)
                #f))))
      (if sp_812
          (let ((sv_813 (parse-ctx-res-val ctx)))
            (let ((sp_815 (let ((np_817 (let rloop_818 ((rcur_819 sp_812) (racc_820 '()))
                            (let ((rnext_821 (let ((sp_822 (peg-ds:lit1 ctx rcur_819 #\, "," "','")))
                                  (if sp_822
                                      (let ((sv_823 (parse-ctx-res-val ctx)))
                                        (let ((sp_824 (c99ds-ws ctx env sp_822)))
                                            (if sp_824
                                                (let ((sv_825 (parse-ctx-res-val ctx)))
                                                  (let ((sp_826 (let ((pred_828 (peg-ds:lit ctx sp_824 "..." 3 #\. "'...'")))
                                                            (if pred_828
                                                                #f
                                                                (begin (parse-ctx-res-val-set! ctx #t) sp_824)))))
                                                      (if sp_826
                                                          (let ((sv_827 (parse-ctx-res-val ctx)))
                                                            (let ((sp_829 (c99ds-parameter_declaration ctx env sp_826)))
                                                                (if sp_829
                                                                    (let ((sv_830 (parse-ctx-res-val ctx)))
                                                                      (begin
                                                                          (parse-ctx-res-val-set! ctx (list sv_823 sv_825 sv_827 sv_830))
                                                                          sp_829))
                                                                    #f)))
                                                          #f)))
                                                #f)))
                                      #f))))
                              (if (and rnext_821 (> rnext_821 rcur_819))
                                  (rloop_818 rnext_821 (cons (parse-ctx-res-val ctx) racc_820))
                                  (begin (parse-ctx-res-val-set! ctx (reverse racc_820)) rcur_819))))))
                      (if np_817
                          (begin
                            (parse-ctx-res-val-set! ctx (cons 'rest (parse-ctx-res-val ctx)))
                            np_817)
                          #f))))
                (if sp_815
                    (let ((sv_816 (parse-ctx-res-val ctx)))
                      (begin
                          (parse-ctx-res-val-set! ctx (list sv_813 sv_816))
                          sp_815))
                    #f)))
          #f))))
      (if rdec_831
          (c99ds-decorate-rule 'parameter_list ctx env pos rdec_831 (parse-ctx-res-val ctx))
          #f)))))

;;; Rule: parameter_declaration [memo]
(define (c99ds-parameter_declaration ctx env pos)
  (peg-ds:rule-memo ctx 'parameter_declaration pos
    (lambda ()
      (let ((rdec_853 (let ((sp_832 (c99ds-declaration_specifiers ctx env pos)))
      (if sp_832
          (let ((sv_833 (parse-ctx-res-val ctx)))
            (let ((sp_834 (let ((opt_836 (or
                            (let ((sp_837 (c99ds-declarator ctx env sp_832)))
                                (if sp_837
                                    (let ((sv_838 (parse-ctx-res-val ctx)))
                                      (let ((sp_839 (let rloop_841 ((rcur_842 sp_837) (racc_843 '()))
                                                (let ((rnext_844 (c99ds-gnu_attribute ctx env rcur_842)))
                                                  (if (and rnext_844 (> rnext_844 rcur_842))
                                                      (rloop_841 rnext_844 (cons (parse-ctx-res-val ctx) racc_843))
                                                      (begin (parse-ctx-res-val-set! ctx (reverse racc_843)) rcur_842))))))
                                          (if sp_839
                                              (let ((sv_840 (parse-ctx-res-val ctx)))
                                                (begin
                                                    (parse-ctx-res-val-set! ctx (list sv_838 sv_840))
                                                    sp_839))
                                              #f)))
                                    #f))
                            (let ((sp_845 (c99ds-abstract_declarator ctx env sp_832)))
                                (if sp_845
                                    (let ((sv_846 (parse-ctx-res-val ctx)))
                                      (let ((sp_847 (let rloop_849 ((rcur_850 sp_845) (racc_851 '()))
                                                (let ((rnext_852 (c99ds-gnu_attribute ctx env rcur_850)))
                                                  (if (and rnext_852 (> rnext_852 rcur_850))
                                                      (rloop_849 rnext_852 (cons (parse-ctx-res-val ctx) racc_851))
                                                      (begin (parse-ctx-res-val-set! ctx (reverse racc_851)) rcur_850))))))
                                          (if sp_847
                                              (let ((sv_848 (parse-ctx-res-val ctx)))
                                                (begin
                                                    (parse-ctx-res-val-set! ctx (list sv_846 sv_848))
                                                    sp_847))
                                              #f)))
                                    #f)))))
                      (if opt_836
                          opt_836
                          (begin (parse-ctx-res-val-set! ctx #f) sp_832)))))
                (if sp_834
                    (let ((sv_835 (parse-ctx-res-val ctx)))
                      (begin
                          (parse-ctx-res-val-set! ctx (list sv_833 sv_835))
                          sp_834))
                    #f)))
          #f))))
      (if rdec_853
          (c99ds-decorate-rule 'parameter_declaration ctx env pos rdec_853 (parse-ctx-res-val ctx))
          #f)))))

;;; Rule: identifier_list [bare]
(define (c99ds-identifier_list ctx env pos)
  (let ((sp_854 (let ((np_856 (c99ds-identifier ctx env pos)))
            (if np_856
                (begin
                  (parse-ctx-res-val-set! ctx (cons 'first (parse-ctx-res-val ctx)))
                  np_856)
                #f))))
      (if sp_854
          (let ((sv_855 (parse-ctx-res-val ctx)))
            (let ((sp_857 (c99ds-ws ctx env sp_854)))
                (if sp_857
                    (let ((sv_858 (parse-ctx-res-val ctx)))
                      (let ((sp_859 (let ((np_861 (let rloop_862 ((rcur_863 sp_857) (racc_864 '()))
                                      (let ((rnext_865 (let ((sp_866 (peg-ds:lit1 ctx rcur_863 #\, "," "','")))
                                            (if sp_866
                                                (let ((sv_867 (parse-ctx-res-val ctx)))
                                                  (let ((sp_868 (c99ds-ws ctx env sp_866)))
                                                      (if sp_868
                                                          (let ((sv_869 (parse-ctx-res-val ctx)))
                                                            (let ((sp_870 (c99ds-identifier ctx env sp_868)))
                                                                (if sp_870
                                                                    (let ((sv_871 (parse-ctx-res-val ctx)))
                                                                      (let ((sp_872 (c99ds-ws ctx env sp_870)))
                                                                          (if sp_872
                                                                              (let ((sv_873 (parse-ctx-res-val ctx)))
                                                                                (begin
                                                                                    (parse-ctx-res-val-set! ctx (list sv_867 sv_869 sv_871 sv_873))
                                                                                    sp_872))
                                                                              #f)))
                                                                    #f)))
                                                          #f)))
                                                #f))))
                                        (if (and rnext_865 (> rnext_865 rcur_863))
                                            (rloop_862 rnext_865 (cons (parse-ctx-res-val ctx) racc_864))
                                            (begin (parse-ctx-res-val-set! ctx (reverse racc_864)) rcur_863))))))
                                (if np_861
                                    (begin
                                      (parse-ctx-res-val-set! ctx (cons 'rest (parse-ctx-res-val ctx)))
                                      np_861)
                                    #f))))
                          (if sp_859
                              (let ((sv_860 (parse-ctx-res-val ctx)))
                                (begin
                                    (parse-ctx-res-val-set! ctx (list sv_855 sv_858 sv_860))
                                    sp_859))
                              #f)))
                    #f)))
          #f)))

;;; Rule: type_name [memo]
(define (c99ds-type_name ctx env pos)
  (peg-ds:rule-memo ctx 'type_name pos
    (lambda ()
      (let ((rdec_879 (let ((sp_874 (c99ds-specifier_qualifier_list ctx env pos)))
      (if sp_874
          (let ((sv_875 (parse-ctx-res-val ctx)))
            (let ((sp_876 (let ((opt_878 (c99ds-abstract_declarator ctx env sp_874)))
                      (if opt_878
                          opt_878
                          (begin (parse-ctx-res-val-set! ctx #f) sp_874)))))
                (if sp_876
                    (let ((sv_877 (parse-ctx-res-val ctx)))
                      (begin
                          (parse-ctx-res-val-set! ctx (list sv_875 sv_877))
                          sp_876))
                    #f)))
          #f))))
      (if rdec_879
          (c99ds-decorate-rule 'type_name ctx env pos rdec_879 (parse-ctx-res-val ctx))
          #f)))))

;;; Rule: abstract_declarator [lr]
(define (c99ds-abstract_declarator ctx env pos)
  (peg-ds:rule-lr ctx 'abstract_declarator pos
    (lambda ()
      (let ((rdec_885 (or
      (let ((sp_880 (c99ds-pointer ctx env pos)))
          (if sp_880
              (let ((sv_881 (parse-ctx-res-val ctx)))
                (let ((sp_882 (let ((opt_884 (c99ds-direct_abstract_declarator ctx env sp_880)))
                          (if opt_884
                              opt_884
                              (begin (parse-ctx-res-val-set! ctx #f) sp_880)))))
                    (if sp_882
                        (let ((sv_883 (parse-ctx-res-val ctx)))
                          (begin
                              (parse-ctx-res-val-set! ctx (list sv_881 sv_883))
                              sp_882))
                        #f)))
              #f))
      (c99ds-direct_abstract_declarator ctx env pos))))
      (if rdec_885
          (c99ds-decorate-rule 'abstract_declarator ctx env pos rdec_885 (parse-ctx-res-val ctx))
          #f)))))

;;; Rule: direct_abstract_declarator [lr]
(define (c99ds-direct_abstract_declarator ctx env pos)
  (peg-ds:rule-lr ctx 'direct_abstract_declarator pos
    (lambda ()
      (let ((rdec_1064 (or
      (let ((sp_886 (c99ds-direct_abstract_declarator ctx env pos)))
          (if sp_886
              (let ((sv_887 (parse-ctx-res-val ctx)))
                (let ((sp_888 (peg-ds:lit1 ctx sp_886 #\[ "[" "'['")))
                    (if sp_888
                        (let ((sv_889 (parse-ctx-res-val ctx)))
                          (let ((sp_890 (c99ds-ws ctx env sp_888)))
                              (if sp_890
                                  (let ((sv_891 (parse-ctx-res-val ctx)))
                                    (let ((sp_892 (peg-ds:lit ctx sp_890 "static" 6 #\s "'static'")))
                                        (if sp_892
                                            (let ((sv_893 (parse-ctx-res-val ctx)))
                                              (let ((sp_894 (let ((pred_896 (c99ds-ident_cont ctx env sp_892)))
                                                        (if pred_896
                                                            #f
                                                            (begin (parse-ctx-res-val-set! ctx #t) sp_892)))))
                                                  (if sp_894
                                                      (let ((sv_895 (parse-ctx-res-val ctx)))
                                                        (let ((sp_897 (c99ds-ws ctx env sp_894)))
                                                            (if sp_897
                                                                (let ((sv_898 (parse-ctx-res-val ctx)))
                                                                  (let ((sp_899 (let ((opt_901 (c99ds-type_qualifier_list ctx env sp_897)))
                                                                            (if opt_901
                                                                                opt_901
                                                                                (begin (parse-ctx-res-val-set! ctx #f) sp_897)))))
                                                                      (if sp_899
                                                                          (let ((sv_900 (parse-ctx-res-val ctx)))
                                                                            (let ((sp_902 (c99ds-assignment_expr ctx env sp_899)))
                                                                                (if sp_902
                                                                                    (let ((sv_903 (parse-ctx-res-val ctx)))
                                                                                      (let ((sp_904 (peg-ds:lit1 ctx sp_902 #\] "]" "']'")))
                                                                                          (if sp_904
                                                                                              (let ((sv_905 (parse-ctx-res-val ctx)))
                                                                                                (let ((sp_906 (c99ds-ws ctx env sp_904)))
                                                                                                    (if sp_906
                                                                                                        (let ((sv_907 (parse-ctx-res-val ctx)))
                                                                                                          (begin
                                                                                                              (parse-ctx-res-val-set! ctx (list sv_887 sv_889 sv_891 sv_893 sv_895 sv_898 sv_900 sv_903 sv_905 sv_907))
                                                                                                              sp_906))
                                                                                                        #f)))
                                                                                              #f)))
                                                                                    #f)))
                                                                          #f)))
                                                                #f)))
                                                      #f)))
                                            #f)))
                                  #f)))
                        #f)))
              #f))
      (let ((sp_908 (c99ds-direct_abstract_declarator ctx env pos)))
          (if sp_908
              (let ((sv_909 (parse-ctx-res-val ctx)))
                (let ((sp_910 (peg-ds:lit1 ctx sp_908 #\[ "[" "'['")))
                    (if sp_910
                        (let ((sv_911 (parse-ctx-res-val ctx)))
                          (let ((sp_912 (c99ds-ws ctx env sp_910)))
                              (if sp_912
                                  (let ((sv_913 (parse-ctx-res-val ctx)))
                                    (let ((sp_914 (c99ds-type_qualifier_list ctx env sp_912)))
                                        (if sp_914
                                            (let ((sv_915 (parse-ctx-res-val ctx)))
                                              (let ((sp_916 (peg-ds:lit ctx sp_914 "static" 6 #\s "'static'")))
                                                  (if sp_916
                                                      (let ((sv_917 (parse-ctx-res-val ctx)))
                                                        (let ((sp_918 (let ((pred_920 (c99ds-ident_cont ctx env sp_916)))
                                                                  (if pred_920
                                                                      #f
                                                                      (begin (parse-ctx-res-val-set! ctx #t) sp_916)))))
                                                            (if sp_918
                                                                (let ((sv_919 (parse-ctx-res-val ctx)))
                                                                  (let ((sp_921 (c99ds-ws ctx env sp_918)))
                                                                      (if sp_921
                                                                          (let ((sv_922 (parse-ctx-res-val ctx)))
                                                                            (let ((sp_923 (c99ds-assignment_expr ctx env sp_921)))
                                                                                (if sp_923
                                                                                    (let ((sv_924 (parse-ctx-res-val ctx)))
                                                                                      (let ((sp_925 (peg-ds:lit1 ctx sp_923 #\] "]" "']'")))
                                                                                          (if sp_925
                                                                                              (let ((sv_926 (parse-ctx-res-val ctx)))
                                                                                                (let ((sp_927 (c99ds-ws ctx env sp_925)))
                                                                                                    (if sp_927
                                                                                                        (let ((sv_928 (parse-ctx-res-val ctx)))
                                                                                                          (begin
                                                                                                              (parse-ctx-res-val-set! ctx (list sv_909 sv_911 sv_913 sv_915 sv_917 sv_919 sv_922 sv_924 sv_926 sv_928))
                                                                                                              sp_927))
                                                                                                        #f)))
                                                                                              #f)))
                                                                                    #f)))
                                                                          #f)))
                                                                #f)))
                                                      #f)))
                                            #f)))
                                  #f)))
                        #f)))
              #f))
      (let ((sp_929 (c99ds-direct_abstract_declarator ctx env pos)))
          (if sp_929
              (let ((sv_930 (parse-ctx-res-val ctx)))
                (let ((sp_931 (peg-ds:lit1 ctx sp_929 #\[ "[" "'['")))
                    (if sp_931
                        (let ((sv_932 (parse-ctx-res-val ctx)))
                          (let ((sp_933 (c99ds-ws ctx env sp_931)))
                              (if sp_933
                                  (let ((sv_934 (parse-ctx-res-val ctx)))
                                    (let ((sp_935 (let ((opt_937 (c99ds-type_qualifier_list ctx env sp_933)))
                                              (if opt_937
                                                  opt_937
                                                  (begin (parse-ctx-res-val-set! ctx #f) sp_933)))))
                                        (if sp_935
                                            (let ((sv_936 (parse-ctx-res-val ctx)))
                                              (let ((sp_938 (peg-ds:lit1 ctx sp_935 #\* "*" "'*'")))
                                                  (if sp_938
                                                      (let ((sv_939 (parse-ctx-res-val ctx)))
                                                        (let ((sp_940 (c99ds-ws ctx env sp_938)))
                                                            (if sp_940
                                                                (let ((sv_941 (parse-ctx-res-val ctx)))
                                                                  (let ((sp_942 (peg-ds:lit1 ctx sp_940 #\] "]" "']'")))
                                                                      (if sp_942
                                                                          (let ((sv_943 (parse-ctx-res-val ctx)))
                                                                            (let ((sp_944 (c99ds-ws ctx env sp_942)))
                                                                                (if sp_944
                                                                                    (let ((sv_945 (parse-ctx-res-val ctx)))
                                                                                      (begin
                                                                                          (parse-ctx-res-val-set! ctx (list sv_930 sv_932 sv_934 sv_936 sv_939 sv_941 sv_943 sv_945))
                                                                                          sp_944))
                                                                                    #f)))
                                                                          #f)))
                                                                #f)))
                                                      #f)))
                                            #f)))
                                  #f)))
                        #f)))
              #f))
      (let ((sp_946 (c99ds-direct_abstract_declarator ctx env pos)))
          (if sp_946
              (let ((sv_947 (parse-ctx-res-val ctx)))
                (let ((sp_948 (peg-ds:lit1 ctx sp_946 #\[ "[" "'['")))
                    (if sp_948
                        (let ((sv_949 (parse-ctx-res-val ctx)))
                          (let ((sp_950 (c99ds-ws ctx env sp_948)))
                              (if sp_950
                                  (let ((sv_951 (parse-ctx-res-val ctx)))
                                    (let ((sp_952 (let ((opt_954 (c99ds-type_qualifier_list ctx env sp_950)))
                                              (if opt_954
                                                  opt_954
                                                  (begin (parse-ctx-res-val-set! ctx #f) sp_950)))))
                                        (if sp_952
                                            (let ((sv_953 (parse-ctx-res-val ctx)))
                                              (let ((sp_955 (let ((opt_957 (c99ds-assignment_expr ctx env sp_952)))
                                                        (if opt_957
                                                            opt_957
                                                            (begin (parse-ctx-res-val-set! ctx #f) sp_952)))))
                                                  (if sp_955
                                                      (let ((sv_956 (parse-ctx-res-val ctx)))
                                                        (let ((sp_958 (peg-ds:lit1 ctx sp_955 #\] "]" "']'")))
                                                            (if sp_958
                                                                (let ((sv_959 (parse-ctx-res-val ctx)))
                                                                  (let ((sp_960 (c99ds-ws ctx env sp_958)))
                                                                      (if sp_960
                                                                          (let ((sv_961 (parse-ctx-res-val ctx)))
                                                                            (begin
                                                                                (parse-ctx-res-val-set! ctx (list sv_947 sv_949 sv_951 sv_953 sv_956 sv_959 sv_961))
                                                                                sp_960))
                                                                          #f)))
                                                                #f)))
                                                      #f)))
                                            #f)))
                                  #f)))
                        #f)))
              #f))
      (let ((sp_962 (c99ds-direct_abstract_declarator ctx env pos)))
          (if sp_962
              (let ((sv_963 (parse-ctx-res-val ctx)))
                (let ((sp_964 (peg-ds:lit1 ctx sp_962 #\( "(" "'('")))
                    (if sp_964
                        (let ((sv_965 (parse-ctx-res-val ctx)))
                          (let ((sp_966 (c99ds-ws ctx env sp_964)))
                              (if sp_966
                                  (let ((sv_967 (parse-ctx-res-val ctx)))
                                    (let ((sp_968 (let ((opt_970 (c99ds-parameter_type_list ctx env sp_966)))
                                              (if opt_970
                                                  opt_970
                                                  (begin (parse-ctx-res-val-set! ctx #f) sp_966)))))
                                        (if sp_968
                                            (let ((sv_969 (parse-ctx-res-val ctx)))
                                              (let ((sp_971 (peg-ds:lit1 ctx sp_968 #\) ")" "')'")))
                                                  (if sp_971
                                                      (let ((sv_972 (parse-ctx-res-val ctx)))
                                                        (let ((sp_973 (c99ds-ws ctx env sp_971)))
                                                            (if sp_973
                                                                (let ((sv_974 (parse-ctx-res-val ctx)))
                                                                  (begin
                                                                      (parse-ctx-res-val-set! ctx (list sv_963 sv_965 sv_967 sv_969 sv_972 sv_974))
                                                                      sp_973))
                                                                #f)))
                                                      #f)))
                                            #f)))
                                  #f)))
                        #f)))
              #f))
      (let ((sp_975 (peg-ds:lit1 ctx pos #\( "(" "'('")))
          (if sp_975
              (let ((sv_976 (parse-ctx-res-val ctx)))
                (let ((sp_977 (c99ds-ws ctx env sp_975)))
                    (if sp_977
                        (let ((sv_978 (parse-ctx-res-val ctx)))
                          (let ((sp_979 (c99ds-abstract_declarator ctx env sp_977)))
                              (if sp_979
                                  (let ((sv_980 (parse-ctx-res-val ctx)))
                                    (let ((sp_981 (peg-ds:lit1 ctx sp_979 #\) ")" "')'")))
                                        (if sp_981
                                            (let ((sv_982 (parse-ctx-res-val ctx)))
                                              (let ((sp_983 (c99ds-ws ctx env sp_981)))
                                                  (if sp_983
                                                      (let ((sv_984 (parse-ctx-res-val ctx)))
                                                        (begin
                                                            (parse-ctx-res-val-set! ctx (list sv_976 sv_978 sv_980 sv_982 sv_984))
                                                            sp_983))
                                                      #f)))
                                            #f)))
                                  #f)))
                        #f)))
              #f))
      (let ((sp_985 (peg-ds:lit1 ctx pos #\[ "[" "'['")))
          (if sp_985
              (let ((sv_986 (parse-ctx-res-val ctx)))
                (let ((sp_987 (c99ds-ws ctx env sp_985)))
                    (if sp_987
                        (let ((sv_988 (parse-ctx-res-val ctx)))
                          (let ((sp_989 (peg-ds:lit ctx sp_987 "static" 6 #\s "'static'")))
                              (if sp_989
                                  (let ((sv_990 (parse-ctx-res-val ctx)))
                                    (let ((sp_991 (let ((pred_993 (c99ds-ident_cont ctx env sp_989)))
                                              (if pred_993
                                                  #f
                                                  (begin (parse-ctx-res-val-set! ctx #t) sp_989)))))
                                        (if sp_991
                                            (let ((sv_992 (parse-ctx-res-val ctx)))
                                              (let ((sp_994 (c99ds-ws ctx env sp_991)))
                                                  (if sp_994
                                                      (let ((sv_995 (parse-ctx-res-val ctx)))
                                                        (let ((sp_996 (let ((opt_998 (c99ds-type_qualifier_list ctx env sp_994)))
                                                                  (if opt_998
                                                                      opt_998
                                                                      (begin (parse-ctx-res-val-set! ctx #f) sp_994)))))
                                                            (if sp_996
                                                                (let ((sv_997 (parse-ctx-res-val ctx)))
                                                                  (let ((sp_999 (c99ds-assignment_expr ctx env sp_996)))
                                                                      (if sp_999
                                                                          (let ((sv_1000 (parse-ctx-res-val ctx)))
                                                                            (let ((sp_1001 (peg-ds:lit1 ctx sp_999 #\] "]" "']'")))
                                                                                (if sp_1001
                                                                                    (let ((sv_1002 (parse-ctx-res-val ctx)))
                                                                                      (let ((sp_1003 (c99ds-ws ctx env sp_1001)))
                                                                                          (if sp_1003
                                                                                              (let ((sv_1004 (parse-ctx-res-val ctx)))
                                                                                                (begin
                                                                                                    (parse-ctx-res-val-set! ctx (list sv_986 sv_988 sv_990 sv_992 sv_995 sv_997 sv_1000 sv_1002 sv_1004))
                                                                                                    sp_1003))
                                                                                              #f)))
                                                                                    #f)))
                                                                          #f)))
                                                                #f)))
                                                      #f)))
                                            #f)))
                                  #f)))
                        #f)))
              #f))
      (let ((sp_1005 (peg-ds:lit1 ctx pos #\[ "[" "'['")))
          (if sp_1005
              (let ((sv_1006 (parse-ctx-res-val ctx)))
                (let ((sp_1007 (c99ds-ws ctx env sp_1005)))
                    (if sp_1007
                        (let ((sv_1008 (parse-ctx-res-val ctx)))
                          (let ((sp_1009 (c99ds-type_qualifier_list ctx env sp_1007)))
                              (if sp_1009
                                  (let ((sv_1010 (parse-ctx-res-val ctx)))
                                    (let ((sp_1011 (peg-ds:lit ctx sp_1009 "static" 6 #\s "'static'")))
                                        (if sp_1011
                                            (let ((sv_1012 (parse-ctx-res-val ctx)))
                                              (let ((sp_1013 (let ((pred_1015 (c99ds-ident_cont ctx env sp_1011)))
                                                        (if pred_1015
                                                            #f
                                                            (begin (parse-ctx-res-val-set! ctx #t) sp_1011)))))
                                                  (if sp_1013
                                                      (let ((sv_1014 (parse-ctx-res-val ctx)))
                                                        (let ((sp_1016 (c99ds-ws ctx env sp_1013)))
                                                            (if sp_1016
                                                                (let ((sv_1017 (parse-ctx-res-val ctx)))
                                                                  (let ((sp_1018 (c99ds-assignment_expr ctx env sp_1016)))
                                                                      (if sp_1018
                                                                          (let ((sv_1019 (parse-ctx-res-val ctx)))
                                                                            (let ((sp_1020 (peg-ds:lit1 ctx sp_1018 #\] "]" "']'")))
                                                                                (if sp_1020
                                                                                    (let ((sv_1021 (parse-ctx-res-val ctx)))
                                                                                      (let ((sp_1022 (c99ds-ws ctx env sp_1020)))
                                                                                          (if sp_1022
                                                                                              (let ((sv_1023 (parse-ctx-res-val ctx)))
                                                                                                (begin
                                                                                                    (parse-ctx-res-val-set! ctx (list sv_1006 sv_1008 sv_1010 sv_1012 sv_1014 sv_1017 sv_1019 sv_1021 sv_1023))
                                                                                                    sp_1022))
                                                                                              #f)))
                                                                                    #f)))
                                                                          #f)))
                                                                #f)))
                                                      #f)))
                                            #f)))
                                  #f)))
                        #f)))
              #f))
      (let ((sp_1024 (peg-ds:lit1 ctx pos #\[ "[" "'['")))
          (if sp_1024
              (let ((sv_1025 (parse-ctx-res-val ctx)))
                (let ((sp_1026 (c99ds-ws ctx env sp_1024)))
                    (if sp_1026
                        (let ((sv_1027 (parse-ctx-res-val ctx)))
                          (let ((sp_1028 (let ((opt_1030 (c99ds-type_qualifier_list ctx env sp_1026)))
                                    (if opt_1030
                                        opt_1030
                                        (begin (parse-ctx-res-val-set! ctx #f) sp_1026)))))
                              (if sp_1028
                                  (let ((sv_1029 (parse-ctx-res-val ctx)))
                                    (let ((sp_1031 (peg-ds:lit1 ctx sp_1028 #\* "*" "'*'")))
                                        (if sp_1031
                                            (let ((sv_1032 (parse-ctx-res-val ctx)))
                                              (let ((sp_1033 (c99ds-ws ctx env sp_1031)))
                                                  (if sp_1033
                                                      (let ((sv_1034 (parse-ctx-res-val ctx)))
                                                        (let ((sp_1035 (peg-ds:lit1 ctx sp_1033 #\] "]" "']'")))
                                                            (if sp_1035
                                                                (let ((sv_1036 (parse-ctx-res-val ctx)))
                                                                  (let ((sp_1037 (c99ds-ws ctx env sp_1035)))
                                                                      (if sp_1037
                                                                          (let ((sv_1038 (parse-ctx-res-val ctx)))
                                                                            (begin
                                                                                (parse-ctx-res-val-set! ctx (list sv_1025 sv_1027 sv_1029 sv_1032 sv_1034 sv_1036 sv_1038))
                                                                                sp_1037))
                                                                          #f)))
                                                                #f)))
                                                      #f)))
                                            #f)))
                                  #f)))
                        #f)))
              #f))
      (let ((sp_1039 (peg-ds:lit1 ctx pos #\[ "[" "'['")))
          (if sp_1039
              (let ((sv_1040 (parse-ctx-res-val ctx)))
                (let ((sp_1041 (c99ds-ws ctx env sp_1039)))
                    (if sp_1041
                        (let ((sv_1042 (parse-ctx-res-val ctx)))
                          (let ((sp_1043 (let ((opt_1045 (c99ds-type_qualifier_list ctx env sp_1041)))
                                    (if opt_1045
                                        opt_1045
                                        (begin (parse-ctx-res-val-set! ctx #f) sp_1041)))))
                              (if sp_1043
                                  (let ((sv_1044 (parse-ctx-res-val ctx)))
                                    (let ((sp_1046 (let ((opt_1048 (c99ds-assignment_expr ctx env sp_1043)))
                                              (if opt_1048
                                                  opt_1048
                                                  (begin (parse-ctx-res-val-set! ctx #f) sp_1043)))))
                                        (if sp_1046
                                            (let ((sv_1047 (parse-ctx-res-val ctx)))
                                              (let ((sp_1049 (peg-ds:lit1 ctx sp_1046 #\] "]" "']'")))
                                                  (if sp_1049
                                                      (let ((sv_1050 (parse-ctx-res-val ctx)))
                                                        (let ((sp_1051 (c99ds-ws ctx env sp_1049)))
                                                            (if sp_1051
                                                                (let ((sv_1052 (parse-ctx-res-val ctx)))
                                                                  (begin
                                                                      (parse-ctx-res-val-set! ctx (list sv_1040 sv_1042 sv_1044 sv_1047 sv_1050 sv_1052))
                                                                      sp_1051))
                                                                #f)))
                                                      #f)))
                                            #f)))
                                  #f)))
                        #f)))
              #f))
      (let ((sp_1053 (peg-ds:lit1 ctx pos #\( "(" "'('")))
          (if sp_1053
              (let ((sv_1054 (parse-ctx-res-val ctx)))
                (let ((sp_1055 (c99ds-ws ctx env sp_1053)))
                    (if sp_1055
                        (let ((sv_1056 (parse-ctx-res-val ctx)))
                          (let ((sp_1057 (let ((opt_1059 (c99ds-parameter_type_list ctx env sp_1055)))
                                    (if opt_1059
                                        opt_1059
                                        (begin (parse-ctx-res-val-set! ctx #f) sp_1055)))))
                              (if sp_1057
                                  (let ((sv_1058 (parse-ctx-res-val ctx)))
                                    (let ((sp_1060 (peg-ds:lit1 ctx sp_1057 #\) ")" "')'")))
                                        (if sp_1060
                                            (let ((sv_1061 (parse-ctx-res-val ctx)))
                                              (let ((sp_1062 (c99ds-ws ctx env sp_1060)))
                                                  (if sp_1062
                                                      (let ((sv_1063 (parse-ctx-res-val ctx)))
                                                        (begin
                                                            (parse-ctx-res-val-set! ctx (list sv_1054 sv_1056 sv_1058 sv_1061 sv_1063))
                                                            sp_1062))
                                                      #f)))
                                            #f)))
                                  #f)))
                        #f)))
              #f)))))
      (if rdec_1064
          (c99ds-decorate-rule 'direct_abstract_declarator ctx env pos rdec_1064 (parse-ctx-res-val ctx))
          #f)))))

;;; Rule: initializer [memo]
(define (c99ds-initializer ctx env pos)
  (peg-ds:rule-memo ctx 'initializer pos
    (lambda ()
      (let ((rdec_1085 (or
      (let ((sp_1065 (peg-ds:lit1 ctx pos #\{ "{" "'{'")))
          (if sp_1065
              (let ((sv_1066 (parse-ctx-res-val ctx)))
                (let ((sp_1067 (c99ds-ws ctx env sp_1065)))
                    (if sp_1067
                        (let ((sv_1068 (parse-ctx-res-val ctx)))
                          (let ((sp_1069 (let ((opt_1071 (let ((sp_1072 (c99ds-initializer_list ctx env sp_1067)))
                                          (if sp_1072
                                              (let ((sv_1073 (parse-ctx-res-val ctx)))
                                                (let ((sp_1074 (let ((opt_1076 (let ((sp_1077 (peg-ds:lit1 ctx sp_1072 #\, "," "','")))
                                                                (if sp_1077
                                                                    (let ((sv_1078 (parse-ctx-res-val ctx)))
                                                                      (let ((sp_1079 (c99ds-ws ctx env sp_1077)))
                                                                          (if sp_1079
                                                                              (let ((sv_1080 (parse-ctx-res-val ctx)))
                                                                                (begin
                                                                                    (parse-ctx-res-val-set! ctx (list sv_1078 sv_1080))
                                                                                    sp_1079))
                                                                              #f)))
                                                                    #f))))
                                                          (if opt_1076
                                                              opt_1076
                                                              (begin (parse-ctx-res-val-set! ctx #f) sp_1072)))))
                                                    (if sp_1074
                                                        (let ((sv_1075 (parse-ctx-res-val ctx)))
                                                          (begin
                                                              (parse-ctx-res-val-set! ctx (list sv_1073 sv_1075))
                                                              sp_1074))
                                                        #f)))
                                              #f))))
                                    (if opt_1071
                                        opt_1071
                                        (begin (parse-ctx-res-val-set! ctx #f) sp_1067)))))
                              (if sp_1069
                                  (let ((sv_1070 (parse-ctx-res-val ctx)))
                                    (let ((sp_1081 (peg-ds:lit1 ctx sp_1069 #\} "}" "'}'")))
                                        (if sp_1081
                                            (let ((sv_1082 (parse-ctx-res-val ctx)))
                                              (let ((sp_1083 (c99ds-ws ctx env sp_1081)))
                                                  (if sp_1083
                                                      (let ((sv_1084 (parse-ctx-res-val ctx)))
                                                        (begin
                                                            (parse-ctx-res-val-set! ctx (list sv_1066 sv_1068 sv_1070 sv_1082 sv_1084))
                                                            sp_1083))
                                                      #f)))
                                            #f)))
                                  #f)))
                        #f)))
              #f))
      (c99ds-assignment_expr ctx env pos))))
      (if rdec_1085
          (c99ds-decorate-rule 'initializer ctx env pos rdec_1085 (parse-ctx-res-val ctx))
          #f)))))

;;; Rule: initializer_list [memo]
(define (c99ds-initializer_list ctx env pos)
  (peg-ds:rule-memo ctx 'initializer_list pos
    (lambda ()
      (let ((rdec_1105 (let ((sp_1086 (let ((np_1088 (c99ds-initializer_item ctx env pos)))
            (if np_1088
                (begin
                  (parse-ctx-res-val-set! ctx (cons 'first (parse-ctx-res-val ctx)))
                  np_1088)
                #f))))
      (if sp_1086
          (let ((sv_1087 (parse-ctx-res-val ctx)))
            (let ((sp_1089 (let ((np_1091 (let rloop_1092 ((rcur_1093 sp_1086) (racc_1094 '()))
                            (let ((rnext_1095 (let ((sp_1096 (peg-ds:lit1 ctx rcur_1093 #\, "," "','")))
                                  (if sp_1096
                                      (let ((sv_1097 (parse-ctx-res-val ctx)))
                                        (let ((sp_1098 (c99ds-ws ctx env sp_1096)))
                                            (if sp_1098
                                                (let ((sv_1099 (parse-ctx-res-val ctx)))
                                                  (let ((sp_1100 (let ((pred_1102 (peg-ds:lit1 ctx sp_1098 #\} "}" "'}'")))
                                                            (if pred_1102
                                                                #f
                                                                (begin (parse-ctx-res-val-set! ctx #t) sp_1098)))))
                                                      (if sp_1100
                                                          (let ((sv_1101 (parse-ctx-res-val ctx)))
                                                            (let ((sp_1103 (c99ds-initializer_item ctx env sp_1100)))
                                                                (if sp_1103
                                                                    (let ((sv_1104 (parse-ctx-res-val ctx)))
                                                                      (begin
                                                                          (parse-ctx-res-val-set! ctx (list sv_1097 sv_1099 sv_1101 sv_1104))
                                                                          sp_1103))
                                                                    #f)))
                                                          #f)))
                                                #f)))
                                      #f))))
                              (if (and rnext_1095 (> rnext_1095 rcur_1093))
                                  (rloop_1092 rnext_1095 (cons (parse-ctx-res-val ctx) racc_1094))
                                  (begin (parse-ctx-res-val-set! ctx (reverse racc_1094)) rcur_1093))))))
                      (if np_1091
                          (begin
                            (parse-ctx-res-val-set! ctx (cons 'rest (parse-ctx-res-val ctx)))
                            np_1091)
                          #f))))
                (if sp_1089
                    (let ((sv_1090 (parse-ctx-res-val ctx)))
                      (begin
                          (parse-ctx-res-val-set! ctx (list sv_1087 sv_1090))
                          sp_1089))
                    #f)))
          #f))))
      (if rdec_1105
          (c99ds-decorate-rule 'initializer_list ctx env pos rdec_1105 (parse-ctx-res-val ctx))
          #f)))))

;;; Rule: initializer_item [memo]
(define (c99ds-initializer_item ctx env pos)
  (peg-ds:rule-memo ctx 'initializer_item pos
    (lambda ()
      (let ((rdec_1111 (let ((sp_1106 (let ((opt_1108 (c99ds-designation ctx env pos)))
            (if opt_1108
                opt_1108
                (begin (parse-ctx-res-val-set! ctx #f) pos)))))
      (if sp_1106
          (let ((sv_1107 (parse-ctx-res-val ctx)))
            (let ((sp_1109 (c99ds-initializer ctx env sp_1106)))
                (if sp_1109
                    (let ((sv_1110 (parse-ctx-res-val ctx)))
                      (begin
                          (parse-ctx-res-val-set! ctx (list sv_1107 sv_1110))
                          sp_1109))
                    #f)))
          #f))))
      (if rdec_1111
          (c99ds-decorate-rule 'initializer_item ctx env pos rdec_1111 (parse-ctx-res-val ctx))
          #f)))))

;;; Rule: designation [memo]
(define (c99ds-designation ctx env pos)
  (peg-ds:rule-memo ctx 'designation pos
    (lambda ()
      (let ((rdec_1124 (let ((sp_1112 (let ((rp1_1118 (c99ds-designator ctx env pos)))
            (if rp1_1118
                (let ((rv1_1119 (parse-ctx-res-val ctx)))
                  (if (<= rp1_1118 pos)
                      (begin (parse-ctx-res-val-set! ctx (list rv1_1119)) rp1_1118)
                      (let rloop_1114 ((rcur_1115 rp1_1118) (racc_1116 (list rv1_1119)))
                        (let ((rnext_1117 (c99ds-designator ctx env rcur_1115)))
                          (if (and rnext_1117 (> rnext_1117 rcur_1115))
                              (rloop_1114 rnext_1117 (cons (parse-ctx-res-val ctx) racc_1116))
                              (begin (parse-ctx-res-val-set! ctx (reverse racc_1116)) rcur_1115))))))
                #f))))
      (if sp_1112
          (let ((sv_1113 (parse-ctx-res-val ctx)))
            (let ((sp_1120 (peg-ds:lit1 ctx sp_1112 #\= "=" "'='")))
                (if sp_1120
                    (let ((sv_1121 (parse-ctx-res-val ctx)))
                      (let ((sp_1122 (c99ds-ws ctx env sp_1120)))
                          (if sp_1122
                              (let ((sv_1123 (parse-ctx-res-val ctx)))
                                (begin
                                    (parse-ctx-res-val-set! ctx (list sv_1113 sv_1121 sv_1123))
                                    sp_1122))
                              #f)))
                    #f)))
          #f))))
      (if rdec_1124
          (c99ds-decorate-rule 'designation ctx env pos rdec_1124 (parse-ctx-res-val ctx))
          #f)))))

;;; Rule: designator [memo]
(define (c99ds-designator ctx env pos)
  (peg-ds:rule-memo ctx 'designator pos
    (lambda ()
      (let ((rdec_1143 (or
      (let ((sp_1125 (peg-ds:lit1 ctx pos #\[ "[" "'['")))
          (if sp_1125
              (let ((sv_1126 (parse-ctx-res-val ctx)))
                (let ((sp_1127 (c99ds-ws ctx env sp_1125)))
                    (if sp_1127
                        (let ((sv_1128 (parse-ctx-res-val ctx)))
                          (let ((sp_1129 (c99ds-constant_expr ctx env sp_1127)))
                              (if sp_1129
                                  (let ((sv_1130 (parse-ctx-res-val ctx)))
                                    (let ((sp_1131 (peg-ds:lit1 ctx sp_1129 #\] "]" "']'")))
                                        (if sp_1131
                                            (let ((sv_1132 (parse-ctx-res-val ctx)))
                                              (let ((sp_1133 (c99ds-ws ctx env sp_1131)))
                                                  (if sp_1133
                                                      (let ((sv_1134 (parse-ctx-res-val ctx)))
                                                        (begin
                                                            (parse-ctx-res-val-set! ctx (list sv_1126 sv_1128 sv_1130 sv_1132 sv_1134))
                                                            sp_1133))
                                                      #f)))
                                            #f)))
                                  #f)))
                        #f)))
              #f))
      (let ((sp_1135 (peg-ds:lit1 ctx pos #\. "." "'.'")))
          (if sp_1135
              (let ((sv_1136 (parse-ctx-res-val ctx)))
                (let ((sp_1137 (c99ds-ws ctx env sp_1135)))
                    (if sp_1137
                        (let ((sv_1138 (parse-ctx-res-val ctx)))
                          (let ((sp_1139 (c99ds-identifier ctx env sp_1137)))
                              (if sp_1139
                                  (let ((sv_1140 (parse-ctx-res-val ctx)))
                                    (let ((sp_1141 (c99ds-ws ctx env sp_1139)))
                                        (if sp_1141
                                            (let ((sv_1142 (parse-ctx-res-val ctx)))
                                              (begin
                                                  (parse-ctx-res-val-set! ctx (list sv_1136 sv_1138 sv_1140 sv_1142))
                                                  sp_1141))
                                            #f)))
                                  #f)))
                        #f)))
              #f)))))
      (if rdec_1143
          (c99ds-decorate-rule 'designator ctx env pos rdec_1143 (parse-ctx-res-val ctx))
          #f)))))

;;; Rule: stmt [memo]
(define (c99ds-stmt ctx env pos)
  (peg-ds:rule-memo ctx 'stmt pos
    (lambda ()
      (or
      (c99ds-labeled_stmt ctx env pos)
      (c99ds-compound_stmt ctx env pos)
      (c99ds-selection_stmt ctx env pos)
      (c99ds-iteration_stmt ctx env pos)
      (c99ds-jump_stmt ctx env pos)
      (c99ds-asm_stmt ctx env pos)
      (c99ds-expr_stmt ctx env pos)))))

;;; Rule: asm_qual [bare]
(define (c99ds-asm_qual ctx env pos)
  (let ((sp_1144 (or
            (peg-ds:lit ctx pos "__volatile__" 12 #\_ "'__volatile__'")
            (peg-ds:lit ctx pos "__volatile" 10 #\_ "'__volatile'")
            (peg-ds:lit ctx pos "volatile" 8 #\v "'volatile'")
            (peg-ds:lit ctx pos "__inline__" 10 #\_ "'__inline__'")
            (peg-ds:lit ctx pos "__inline" 8 #\_ "'__inline'")
            (peg-ds:lit ctx pos "inline" 6 #\i "'inline'")
            (peg-ds:lit ctx pos "goto" 4 #\g "'goto'"))))
      (if sp_1144
          (let ((sv_1145 (parse-ctx-res-val ctx)))
            (let ((sp_1146 (let ((pred_1148 (c99ds-ident_cont ctx env sp_1144)))
                      (if pred_1148
                          #f
                          (begin (parse-ctx-res-val-set! ctx #t) sp_1144)))))
                (if sp_1146
                    (let ((sv_1147 (parse-ctx-res-val ctx)))
                      (let ((sp_1149 (c99ds-ws ctx env sp_1146)))
                          (if sp_1149
                              (let ((sv_1150 (parse-ctx-res-val ctx)))
                                (begin
                                    (parse-ctx-res-val-set! ctx (list sv_1145 sv_1147 sv_1150))
                                    sp_1149))
                              #f)))
                    #f)))
          #f)))

;;; Rule: asm_goto_labels [memo]
(define (c99ds-asm_goto_labels ctx env pos)
  (peg-ds:rule-memo ctx 'asm_goto_labels pos
    (lambda ()
      (let ((sp_1151 (peg-ds:lit1 ctx pos #\: ":" "':'")))
      (if sp_1151
          (let ((sv_1152 (parse-ctx-res-val ctx)))
            (let ((sp_1153 (c99ds-ws ctx env sp_1151)))
                (if sp_1153
                    (let ((sv_1154 (parse-ctx-res-val ctx)))
                      (let ((sp_1155 (let ((opt_1157 (let ((sp_1158 (c99ds-identifier ctx env sp_1153)))
                                      (if sp_1158
                                          (let ((sv_1159 (parse-ctx-res-val ctx)))
                                            (let ((sp_1160 (c99ds-ws ctx env sp_1158)))
                                                (if sp_1160
                                                    (let ((sv_1161 (parse-ctx-res-val ctx)))
                                                      (let ((sp_1162 (let rloop_1164 ((rcur_1165 sp_1160) (racc_1166 '()))
                                                                (let ((rnext_1167 (let ((sp_1168 (peg-ds:lit1 ctx rcur_1165 #\, "," "','")))
                                                                      (if sp_1168
                                                                          (let ((sv_1169 (parse-ctx-res-val ctx)))
                                                                            (let ((sp_1170 (c99ds-ws ctx env sp_1168)))
                                                                                (if sp_1170
                                                                                    (let ((sv_1171 (parse-ctx-res-val ctx)))
                                                                                      (let ((sp_1172 (c99ds-identifier ctx env sp_1170)))
                                                                                          (if sp_1172
                                                                                              (let ((sv_1173 (parse-ctx-res-val ctx)))
                                                                                                (let ((sp_1174 (c99ds-ws ctx env sp_1172)))
                                                                                                    (if sp_1174
                                                                                                        (let ((sv_1175 (parse-ctx-res-val ctx)))
                                                                                                          (begin
                                                                                                              (parse-ctx-res-val-set! ctx (list sv_1169 sv_1171 sv_1173 sv_1175))
                                                                                                              sp_1174))
                                                                                                        #f)))
                                                                                              #f)))
                                                                                    #f)))
                                                                          #f))))
                                                                  (if (and rnext_1167 (> rnext_1167 rcur_1165))
                                                                      (rloop_1164 rnext_1167 (cons (parse-ctx-res-val ctx) racc_1166))
                                                                      (begin (parse-ctx-res-val-set! ctx (reverse racc_1166)) rcur_1165))))))
                                                          (if sp_1162
                                                              (let ((sv_1163 (parse-ctx-res-val ctx)))
                                                                (begin
                                                                    (parse-ctx-res-val-set! ctx (list sv_1159 sv_1161 sv_1163))
                                                                    sp_1162))
                                                              #f)))
                                                    #f)))
                                          #f))))
                                (if opt_1157
                                    opt_1157
                                    (begin (parse-ctx-res-val-set! ctx #f) sp_1153)))))
                          (if sp_1155
                              (let ((sv_1156 (parse-ctx-res-val ctx)))
                                (begin
                                    (parse-ctx-res-val-set! ctx (list sv_1152 sv_1154 sv_1156))
                                    sp_1155))
                              #f)))
                    #f)))
          #f)))))

;;; Rule: asm_stmt [memo]
(define (c99ds-asm_stmt ctx env pos)
  (peg-ds:rule-memo ctx 'asm_stmt pos
    (lambda ()
      (let ((rdec_1215 (let ((sp_1176 (or
            (peg-ds:lit ctx pos "__asm__" 7 #\_ "'__asm__'")
            (peg-ds:lit ctx pos "__asm" 5 #\_ "'__asm'")
            (peg-ds:lit ctx pos "asm" 3 #\a "'asm'"))))
      (if sp_1176
          (let ((sv_1177 (parse-ctx-res-val ctx)))
            (let ((sp_1178 (let ((pred_1180 (c99ds-ident_cont ctx env sp_1176)))
                      (if pred_1180
                          #f
                          (begin (parse-ctx-res-val-set! ctx #t) sp_1176)))))
                (if sp_1178
                    (let ((sv_1179 (parse-ctx-res-val ctx)))
                      (let ((sp_1181 (c99ds-ws ctx env sp_1178)))
                          (if sp_1181
                              (let ((sv_1182 (parse-ctx-res-val ctx)))
                                (let ((sp_1183 (let rloop_1185 ((rcur_1186 sp_1181) (racc_1187 '()))
                                          (let ((rnext_1188 (c99ds-asm_qual ctx env rcur_1186)))
                                            (if (and rnext_1188 (> rnext_1188 rcur_1186))
                                                (rloop_1185 rnext_1188 (cons (parse-ctx-res-val ctx) racc_1187))
                                                (begin (parse-ctx-res-val-set! ctx (reverse racc_1187)) rcur_1186))))))
                                    (if sp_1183
                                        (let ((sv_1184 (parse-ctx-res-val ctx)))
                                          (let ((sp_1189 (peg-ds:lit1 ctx sp_1183 #\( "(" "'('")))
                                              (if sp_1189
                                                  (let ((sv_1190 (parse-ctx-res-val ctx)))
                                                    (let ((sp_1191 (c99ds-ws ctx env sp_1189)))
                                                        (if sp_1191
                                                            (let ((sv_1192 (parse-ctx-res-val ctx)))
                                                              (let ((sp_1193 (c99ds-asm_template ctx env sp_1191)))
                                                                  (if sp_1193
                                                                      (let ((sv_1194 (parse-ctx-res-val ctx)))
                                                                        (let ((sp_1195 (let ((opt_1197 (c99ds-asm_outputs ctx env sp_1193)))
                                                                                  (if opt_1197
                                                                                      opt_1197
                                                                                      (begin (parse-ctx-res-val-set! ctx #f) sp_1193)))))
                                                                            (if sp_1195
                                                                                (let ((sv_1196 (parse-ctx-res-val ctx)))
                                                                                  (let ((sp_1198 (let ((opt_1200 (c99ds-asm_inputs ctx env sp_1195)))
                                                                                            (if opt_1200
                                                                                                opt_1200
                                                                                                (begin (parse-ctx-res-val-set! ctx #f) sp_1195)))))
                                                                                      (if sp_1198
                                                                                          (let ((sv_1199 (parse-ctx-res-val ctx)))
                                                                                            (let ((sp_1201 (let ((opt_1203 (c99ds-asm_clobbers ctx env sp_1198)))
                                                                                                      (if opt_1203
                                                                                                          opt_1203
                                                                                                          (begin (parse-ctx-res-val-set! ctx #f) sp_1198)))))
                                                                                                (if sp_1201
                                                                                                    (let ((sv_1202 (parse-ctx-res-val ctx)))
                                                                                                      (let ((sp_1204 (let ((opt_1206 (c99ds-asm_goto_labels ctx env sp_1201)))
                                                                                                                (if opt_1206
                                                                                                                    opt_1206
                                                                                                                    (begin (parse-ctx-res-val-set! ctx #f) sp_1201)))))
                                                                                                          (if sp_1204
                                                                                                              (let ((sv_1205 (parse-ctx-res-val ctx)))
                                                                                                                (let ((sp_1207 (peg-ds:lit1 ctx sp_1204 #\) ")" "')'")))
                                                                                                                    (if sp_1207
                                                                                                                        (let ((sv_1208 (parse-ctx-res-val ctx)))
                                                                                                                          (let ((sp_1209 (c99ds-ws ctx env sp_1207)))
                                                                                                                              (if sp_1209
                                                                                                                                  (let ((sv_1210 (parse-ctx-res-val ctx)))
                                                                                                                                    (let ((sp_1211 (peg-ds:lit1 ctx sp_1209 #\; ";" "';'")))
                                                                                                                                        (if sp_1211
                                                                                                                                            (let ((sv_1212 (parse-ctx-res-val ctx)))
                                                                                                                                              (let ((sp_1213 (c99ds-ws ctx env sp_1211)))
                                                                                                                                                  (if sp_1213
                                                                                                                                                      (let ((sv_1214 (parse-ctx-res-val ctx)))
                                                                                                                                                        (begin
                                                                                                                                                            (parse-ctx-res-val-set! ctx (list sv_1177 sv_1179 sv_1182 sv_1184 sv_1190 sv_1192 sv_1194 sv_1196 sv_1199 sv_1202 sv_1205 sv_1208 sv_1210 sv_1212 sv_1214))
                                                                                                                                                            sp_1213))
                                                                                                                                                      #f)))
                                                                                                                                            #f)))
                                                                                                                                  #f)))
                                                                                                                        #f)))
                                                                                                              #f)))
                                                                                                    #f)))
                                                                                          #f)))
                                                                                #f)))
                                                                      #f)))
                                                            #f)))
                                                  #f)))
                                        #f)))
                              #f)))
                    #f)))
          #f))))
      (if rdec_1215
          (c99ds-decorate-rule 'asm_stmt ctx env pos rdec_1215 (parse-ctx-res-val ctx))
          #f)))))

;;; Rule: asm_template [memo]
(define (c99ds-asm_template ctx env pos)
  (peg-ds:rule-memo ctx 'asm_template pos
    (lambda ()
      (let ((rdec_1230 (let ((rp1_1220 (let ((sp_1222 (c99ds-string_literal ctx env pos)))
            (if sp_1222
                (let ((sv_1223 (parse-ctx-res-val ctx)))
                  (let ((sp_1224 (c99ds-ws ctx env sp_1222)))
                      (if sp_1224
                          (let ((sv_1225 (parse-ctx-res-val ctx)))
                            (begin
                                (parse-ctx-res-val-set! ctx (list sv_1223 sv_1225))
                                sp_1224))
                          #f)))
                #f))))
      (if rp1_1220
          (let ((rv1_1221 (parse-ctx-res-val ctx)))
            (if (<= rp1_1220 pos)
                (begin (parse-ctx-res-val-set! ctx (list rv1_1221)) rp1_1220)
                (let rloop_1216 ((rcur_1217 rp1_1220) (racc_1218 (list rv1_1221)))
                  (let ((rnext_1219 (let ((sp_1226 (c99ds-string_literal ctx env rcur_1217)))
                    (if sp_1226
                        (let ((sv_1227 (parse-ctx-res-val ctx)))
                          (let ((sp_1228 (c99ds-ws ctx env sp_1226)))
                              (if sp_1228
                                  (let ((sv_1229 (parse-ctx-res-val ctx)))
                                    (begin
                                        (parse-ctx-res-val-set! ctx (list sv_1227 sv_1229))
                                        sp_1228))
                                  #f)))
                        #f))))
                    (if (and rnext_1219 (> rnext_1219 rcur_1217))
                        (rloop_1216 rnext_1219 (cons (parse-ctx-res-val ctx) racc_1218))
                        (begin (parse-ctx-res-val-set! ctx (reverse racc_1218)) rcur_1217))))))
          #f))))
      (if rdec_1230
          (c99ds-decorate-rule 'asm_template ctx env pos rdec_1230 (parse-ctx-res-val ctx))
          #f)))))

;;; Rule: asm_outputs [memo]
(define (c99ds-asm_outputs ctx env pos)
  (peg-ds:rule-memo ctx 'asm_outputs pos
    (lambda ()
      (let ((rdec_1238 (let ((sp_1231 (peg-ds:lit1 ctx pos #\: ":" "':'")))
      (if sp_1231
          (let ((sv_1232 (parse-ctx-res-val ctx)))
            (let ((sp_1233 (c99ds-ws ctx env sp_1231)))
                (if sp_1233
                    (let ((sv_1234 (parse-ctx-res-val ctx)))
                      (let ((sp_1235 (let ((opt_1237 (c99ds-asm_operand_list ctx env sp_1233)))
                                (if opt_1237
                                    opt_1237
                                    (begin (parse-ctx-res-val-set! ctx #f) sp_1233)))))
                          (if sp_1235
                              (let ((sv_1236 (parse-ctx-res-val ctx)))
                                (begin
                                    (parse-ctx-res-val-set! ctx (list sv_1232 sv_1234 sv_1236))
                                    sp_1235))
                              #f)))
                    #f)))
          #f))))
      (if rdec_1238
          (c99ds-decorate-rule 'asm_outputs ctx env pos rdec_1238 (parse-ctx-res-val ctx))
          #f)))))

;;; Rule: asm_inputs [memo]
(define (c99ds-asm_inputs ctx env pos)
  (peg-ds:rule-memo ctx 'asm_inputs pos
    (lambda ()
      (let ((rdec_1246 (let ((sp_1239 (peg-ds:lit1 ctx pos #\: ":" "':'")))
      (if sp_1239
          (let ((sv_1240 (parse-ctx-res-val ctx)))
            (let ((sp_1241 (c99ds-ws ctx env sp_1239)))
                (if sp_1241
                    (let ((sv_1242 (parse-ctx-res-val ctx)))
                      (let ((sp_1243 (let ((opt_1245 (c99ds-asm_operand_list ctx env sp_1241)))
                                (if opt_1245
                                    opt_1245
                                    (begin (parse-ctx-res-val-set! ctx #f) sp_1241)))))
                          (if sp_1243
                              (let ((sv_1244 (parse-ctx-res-val ctx)))
                                (begin
                                    (parse-ctx-res-val-set! ctx (list sv_1240 sv_1242 sv_1244))
                                    sp_1243))
                              #f)))
                    #f)))
          #f))))
      (if rdec_1246
          (c99ds-decorate-rule 'asm_inputs ctx env pos rdec_1246 (parse-ctx-res-val ctx))
          #f)))))

;;; Rule: asm_clobbers [memo]
(define (c99ds-asm_clobbers ctx env pos)
  (peg-ds:rule-memo ctx 'asm_clobbers pos
    (lambda ()
      (let ((rdec_1254 (let ((sp_1247 (peg-ds:lit1 ctx pos #\: ":" "':'")))
      (if sp_1247
          (let ((sv_1248 (parse-ctx-res-val ctx)))
            (let ((sp_1249 (c99ds-ws ctx env sp_1247)))
                (if sp_1249
                    (let ((sv_1250 (parse-ctx-res-val ctx)))
                      (let ((sp_1251 (let ((opt_1253 (c99ds-asm_clobber_list ctx env sp_1249)))
                                (if opt_1253
                                    opt_1253
                                    (begin (parse-ctx-res-val-set! ctx #f) sp_1249)))))
                          (if sp_1251
                              (let ((sv_1252 (parse-ctx-res-val ctx)))
                                (begin
                                    (parse-ctx-res-val-set! ctx (list sv_1248 sv_1250 sv_1252))
                                    sp_1251))
                              #f)))
                    #f)))
          #f))))
      (if rdec_1254
          (c99ds-decorate-rule 'asm_clobbers ctx env pos rdec_1254 (parse-ctx-res-val ctx))
          #f)))))

;;; Rule: asm_operand_list [memo]
(define (c99ds-asm_operand_list ctx env pos)
  (peg-ds:rule-memo ctx 'asm_operand_list pos
    (lambda ()
      (let ((rdec_1271 (let ((sp_1255 (let ((np_1257 (c99ds-asm_operand ctx env pos)))
            (if np_1257
                (begin
                  (parse-ctx-res-val-set! ctx (cons 'first (parse-ctx-res-val ctx)))
                  np_1257)
                #f))))
      (if sp_1255
          (let ((sv_1256 (parse-ctx-res-val ctx)))
            (let ((sp_1258 (let ((np_1260 (let rloop_1261 ((rcur_1262 sp_1255) (racc_1263 '()))
                            (let ((rnext_1264 (let ((sp_1265 (peg-ds:lit1 ctx rcur_1262 #\, "," "','")))
                                  (if sp_1265
                                      (let ((sv_1266 (parse-ctx-res-val ctx)))
                                        (let ((sp_1267 (c99ds-ws ctx env sp_1265)))
                                            (if sp_1267
                                                (let ((sv_1268 (parse-ctx-res-val ctx)))
                                                  (let ((sp_1269 (c99ds-asm_operand ctx env sp_1267)))
                                                      (if sp_1269
                                                          (let ((sv_1270 (parse-ctx-res-val ctx)))
                                                            (begin
                                                                (parse-ctx-res-val-set! ctx (list sv_1266 sv_1268 sv_1270))
                                                                sp_1269))
                                                          #f)))
                                                #f)))
                                      #f))))
                              (if (and rnext_1264 (> rnext_1264 rcur_1262))
                                  (rloop_1261 rnext_1264 (cons (parse-ctx-res-val ctx) racc_1263))
                                  (begin (parse-ctx-res-val-set! ctx (reverse racc_1263)) rcur_1262))))))
                      (if np_1260
                          (begin
                            (parse-ctx-res-val-set! ctx (cons 'rest (parse-ctx-res-val ctx)))
                            np_1260)
                          #f))))
                (if sp_1258
                    (let ((sv_1259 (parse-ctx-res-val ctx)))
                      (begin
                          (parse-ctx-res-val-set! ctx (list sv_1256 sv_1259))
                          sp_1258))
                    #f)))
          #f))))
      (if rdec_1271
          (c99ds-decorate-rule 'asm_operand_list ctx env pos rdec_1271 (parse-ctx-res-val ctx))
          #f)))))

;;; Rule: asm_operand [memo]
(define (c99ds-asm_operand ctx env pos)
  (peg-ds:rule-memo ctx 'asm_operand pos
    (lambda ()
      (let ((rdec_1299 (let ((sp_1272 (let ((opt_1274 (let ((sp_1275 (peg-ds:lit1 ctx pos #\[ "[" "'['")))
                  (if sp_1275
                      (let ((sv_1276 (parse-ctx-res-val ctx)))
                        (let ((sp_1277 (c99ds-ws ctx env sp_1275)))
                            (if sp_1277
                                (let ((sv_1278 (parse-ctx-res-val ctx)))
                                  (let ((sp_1279 (c99ds-identifier ctx env sp_1277)))
                                      (if sp_1279
                                          (let ((sv_1280 (parse-ctx-res-val ctx)))
                                            (let ((sp_1281 (c99ds-ws ctx env sp_1279)))
                                                (if sp_1281
                                                    (let ((sv_1282 (parse-ctx-res-val ctx)))
                                                      (let ((sp_1283 (peg-ds:lit1 ctx sp_1281 #\] "]" "']'")))
                                                          (if sp_1283
                                                              (let ((sv_1284 (parse-ctx-res-val ctx)))
                                                                (let ((sp_1285 (c99ds-ws ctx env sp_1283)))
                                                                    (if sp_1285
                                                                        (let ((sv_1286 (parse-ctx-res-val ctx)))
                                                                          (begin
                                                                              (parse-ctx-res-val-set! ctx (list sv_1276 sv_1278 sv_1280 sv_1282 sv_1284 sv_1286))
                                                                              sp_1285))
                                                                        #f)))
                                                              #f)))
                                                    #f)))
                                          #f)))
                                #f)))
                      #f))))
            (if opt_1274
                opt_1274
                (begin (parse-ctx-res-val-set! ctx #f) pos)))))
      (if sp_1272
          (let ((sv_1273 (parse-ctx-res-val ctx)))
            (let ((sp_1287 (c99ds-asm_template ctx env sp_1272)))
                (if sp_1287
                    (let ((sv_1288 (parse-ctx-res-val ctx)))
                      (let ((sp_1289 (peg-ds:lit1 ctx sp_1287 #\( "(" "'('")))
                          (if sp_1289
                              (let ((sv_1290 (parse-ctx-res-val ctx)))
                                (let ((sp_1291 (c99ds-ws ctx env sp_1289)))
                                    (if sp_1291
                                        (let ((sv_1292 (parse-ctx-res-val ctx)))
                                          (let ((sp_1293 (c99ds-expr ctx env sp_1291)))
                                              (if sp_1293
                                                  (let ((sv_1294 (parse-ctx-res-val ctx)))
                                                    (let ((sp_1295 (peg-ds:lit1 ctx sp_1293 #\) ")" "')'")))
                                                        (if sp_1295
                                                            (let ((sv_1296 (parse-ctx-res-val ctx)))
                                                              (let ((sp_1297 (c99ds-ws ctx env sp_1295)))
                                                                  (if sp_1297
                                                                      (let ((sv_1298 (parse-ctx-res-val ctx)))
                                                                        (begin
                                                                            (parse-ctx-res-val-set! ctx (list sv_1273 sv_1288 sv_1290 sv_1292 sv_1294 sv_1296 sv_1298))
                                                                            sp_1297))
                                                                      #f)))
                                                            #f)))
                                                  #f)))
                                        #f)))
                              #f)))
                    #f)))
          #f))))
      (if rdec_1299
          (c99ds-decorate-rule 'asm_operand ctx env pos rdec_1299 (parse-ctx-res-val ctx))
          #f)))))

;;; Rule: asm_clobber_list [memo]
(define (c99ds-asm_clobber_list ctx env pos)
  (peg-ds:rule-memo ctx 'asm_clobber_list pos
    (lambda ()
      (let ((rdec_1316 (let ((sp_1300 (let ((np_1302 (c99ds-asm_template ctx env pos)))
            (if np_1302
                (begin
                  (parse-ctx-res-val-set! ctx (cons 'first (parse-ctx-res-val ctx)))
                  np_1302)
                #f))))
      (if sp_1300
          (let ((sv_1301 (parse-ctx-res-val ctx)))
            (let ((sp_1303 (let ((np_1305 (let rloop_1306 ((rcur_1307 sp_1300) (racc_1308 '()))
                            (let ((rnext_1309 (let ((sp_1310 (peg-ds:lit1 ctx rcur_1307 #\, "," "','")))
                                  (if sp_1310
                                      (let ((sv_1311 (parse-ctx-res-val ctx)))
                                        (let ((sp_1312 (c99ds-ws ctx env sp_1310)))
                                            (if sp_1312
                                                (let ((sv_1313 (parse-ctx-res-val ctx)))
                                                  (let ((sp_1314 (c99ds-asm_template ctx env sp_1312)))
                                                      (if sp_1314
                                                          (let ((sv_1315 (parse-ctx-res-val ctx)))
                                                            (begin
                                                                (parse-ctx-res-val-set! ctx (list sv_1311 sv_1313 sv_1315))
                                                                sp_1314))
                                                          #f)))
                                                #f)))
                                      #f))))
                              (if (and rnext_1309 (> rnext_1309 rcur_1307))
                                  (rloop_1306 rnext_1309 (cons (parse-ctx-res-val ctx) racc_1308))
                                  (begin (parse-ctx-res-val-set! ctx (reverse racc_1308)) rcur_1307))))))
                      (if np_1305
                          (begin
                            (parse-ctx-res-val-set! ctx (cons 'rest (parse-ctx-res-val ctx)))
                            np_1305)
                          #f))))
                (if sp_1303
                    (let ((sv_1304 (parse-ctx-res-val ctx)))
                      (begin
                          (parse-ctx-res-val-set! ctx (list sv_1301 sv_1304))
                          sp_1303))
                    #f)))
          #f))))
      (if rdec_1316
          (c99ds-decorate-rule 'asm_clobber_list ctx env pos rdec_1316 (parse-ctx-res-val ctx))
          #f)))))

;;; Rule: labeled_stmt [memo]
(define (c99ds-labeled_stmt ctx env pos)
  (peg-ds:rule-memo ctx 'labeled_stmt pos
    (lambda ()
      (let ((rdec_1355 (or
      (let ((sp_1317 (peg-ds:lit ctx pos "case" 4 #\c "'case'")))
          (if sp_1317
              (let ((sv_1318 (parse-ctx-res-val ctx)))
                (let ((sp_1319 (let ((pred_1321 (c99ds-ident_cont ctx env sp_1317)))
                          (if pred_1321
                              #f
                              (begin (parse-ctx-res-val-set! ctx #t) sp_1317)))))
                    (if sp_1319
                        (let ((sv_1320 (parse-ctx-res-val ctx)))
                          (let ((sp_1322 (c99ds-ws ctx env sp_1319)))
                              (if sp_1322
                                  (let ((sv_1323 (parse-ctx-res-val ctx)))
                                    (let ((sp_1324 (c99ds-constant_expr ctx env sp_1322)))
                                        (if sp_1324
                                            (let ((sv_1325 (parse-ctx-res-val ctx)))
                                              (let ((sp_1326 (peg-ds:lit1 ctx sp_1324 #\: ":" "':'")))
                                                  (if sp_1326
                                                      (let ((sv_1327 (parse-ctx-res-val ctx)))
                                                        (let ((sp_1328 (c99ds-ws ctx env sp_1326)))
                                                            (if sp_1328
                                                                (let ((sv_1329 (parse-ctx-res-val ctx)))
                                                                  (let ((sp_1330 (c99ds-stmt ctx env sp_1328)))
                                                                      (if sp_1330
                                                                          (let ((sv_1331 (parse-ctx-res-val ctx)))
                                                                            (begin
                                                                                (parse-ctx-res-val-set! ctx (list sv_1318 sv_1320 sv_1323 sv_1325 sv_1327 sv_1329 sv_1331))
                                                                                sp_1330))
                                                                          #f)))
                                                                #f)))
                                                      #f)))
                                            #f)))
                                  #f)))
                        #f)))
              #f))
      (let ((sp_1332 (peg-ds:lit ctx pos "default" 7 #\d "'default'")))
          (if sp_1332
              (let ((sv_1333 (parse-ctx-res-val ctx)))
                (let ((sp_1334 (let ((pred_1336 (c99ds-ident_cont ctx env sp_1332)))
                          (if pred_1336
                              #f
                              (begin (parse-ctx-res-val-set! ctx #t) sp_1332)))))
                    (if sp_1334
                        (let ((sv_1335 (parse-ctx-res-val ctx)))
                          (let ((sp_1337 (c99ds-ws ctx env sp_1334)))
                              (if sp_1337
                                  (let ((sv_1338 (parse-ctx-res-val ctx)))
                                    (let ((sp_1339 (peg-ds:lit1 ctx sp_1337 #\: ":" "':'")))
                                        (if sp_1339
                                            (let ((sv_1340 (parse-ctx-res-val ctx)))
                                              (let ((sp_1341 (c99ds-ws ctx env sp_1339)))
                                                  (if sp_1341
                                                      (let ((sv_1342 (parse-ctx-res-val ctx)))
                                                        (let ((sp_1343 (c99ds-stmt ctx env sp_1341)))
                                                            (if sp_1343
                                                                (let ((sv_1344 (parse-ctx-res-val ctx)))
                                                                  (begin
                                                                      (parse-ctx-res-val-set! ctx (list sv_1333 sv_1335 sv_1338 sv_1340 sv_1342 sv_1344))
                                                                      sp_1343))
                                                                #f)))
                                                      #f)))
                                            #f)))
                                  #f)))
                        #f)))
              #f))
      (let ((sp_1345 (c99ds-identifier ctx env pos)))
          (if sp_1345
              (let ((sv_1346 (parse-ctx-res-val ctx)))
                (let ((sp_1347 (c99ds-ws ctx env sp_1345)))
                    (if sp_1347
                        (let ((sv_1348 (parse-ctx-res-val ctx)))
                          (let ((sp_1349 (peg-ds:lit1 ctx sp_1347 #\: ":" "':'")))
                              (if sp_1349
                                  (let ((sv_1350 (parse-ctx-res-val ctx)))
                                    (let ((sp_1351 (c99ds-ws ctx env sp_1349)))
                                        (if sp_1351
                                            (let ((sv_1352 (parse-ctx-res-val ctx)))
                                              (let ((sp_1353 (c99ds-stmt ctx env sp_1351)))
                                                  (if sp_1353
                                                      (let ((sv_1354 (parse-ctx-res-val ctx)))
                                                        (begin
                                                            (parse-ctx-res-val-set! ctx (list sv_1346 sv_1348 sv_1350 sv_1352 sv_1354))
                                                            sp_1353))
                                                      #f)))
                                            #f)))
                                  #f)))
                        #f)))
              #f)))))
      (if rdec_1355
          (c99ds-decorate-rule 'labeled_stmt ctx env pos rdec_1355 (parse-ctx-res-val ctx))
          #f)))))

;;; Rule: compound_stmt [bare]
(define (c99ds-compound_stmt ctx env pos)
  (c99ds-override-compound-stmt ctx env pos))

;;; Rule: block_item [bare]
(define (c99ds-block_item ctx env pos)
  (c99ds-stmt_or_decl ctx env pos))

;;; Rule: stmt_or_decl [memo]
(define (c99ds-stmt_or_decl ctx env pos)
  (peg-ds:rule-memo ctx 'stmt_or_decl pos
    (lambda ()
      (or
      (c99ds-explicit_declaration ctx env pos)
      (c99ds-labeled_stmt ctx env pos)
      (c99ds-compound_stmt ctx env pos)
      (c99ds-selection_stmt ctx env pos)
      (c99ds-iteration_stmt ctx env pos)
      (c99ds-jump_stmt ctx env pos)
      (c99ds-asm_stmt ctx env pos)
      (c99ds-typedef_declaration ctx env pos)
      (c99ds-expr_stmt ctx env pos)))))

;;; Rule: expr_stmt [memo]
(define (c99ds-expr_stmt ctx env pos)
  (peg-ds:rule-memo ctx 'expr_stmt pos
    (lambda ()
      (let ((rdec_1363 (let ((sp_1356 (let ((opt_1358 (c99ds-expr ctx env pos)))
            (if opt_1358
                opt_1358
                (begin (parse-ctx-res-val-set! ctx #f) pos)))))
      (if sp_1356
          (let ((sv_1357 (parse-ctx-res-val ctx)))
            (let ((sp_1359 (peg-ds:lit1 ctx sp_1356 #\; ";" "';'")))
                (if sp_1359
                    (let ((sv_1360 (parse-ctx-res-val ctx)))
                      (let ((sp_1361 (c99ds-ws ctx env sp_1359)))
                          (if sp_1361
                              (let ((sv_1362 (parse-ctx-res-val ctx)))
                                (begin
                                    (parse-ctx-res-val-set! ctx (list sv_1357 sv_1360 sv_1362))
                                    sp_1361))
                              #f)))
                    #f)))
          #f))))
      (if rdec_1363
          (c99ds-decorate-rule 'expr_stmt ctx env pos rdec_1363 (parse-ctx-res-val ctx))
          #f)))))

;;; Rule: selection_stmt [memo]
(define (c99ds-selection_stmt ctx env pos)
  (peg-ds:rule-memo ctx 'selection_stmt pos
    (lambda ()
      (let ((rdec_1414 (or
      (let ((sp_1364 (peg-ds:lit ctx pos "if" 2 #\i "'if'")))
          (if sp_1364
              (let ((sv_1365 (parse-ctx-res-val ctx)))
                (let ((sp_1366 (let ((pred_1368 (c99ds-ident_cont ctx env sp_1364)))
                          (if pred_1368
                              #f
                              (begin (parse-ctx-res-val-set! ctx #t) sp_1364)))))
                    (if sp_1366
                        (let ((sv_1367 (parse-ctx-res-val ctx)))
                          (let ((sp_1369 (c99ds-ws ctx env sp_1366)))
                              (if sp_1369
                                  (let ((sv_1370 (parse-ctx-res-val ctx)))
                                    (let ((sp_1371 (peg-ds:lit1 ctx sp_1369 #\( "(" "'('")))
                                        (if sp_1371
                                            (let ((sv_1372 (parse-ctx-res-val ctx)))
                                              (let ((sp_1373 (c99ds-ws ctx env sp_1371)))
                                                  (if sp_1373
                                                      (let ((sv_1374 (parse-ctx-res-val ctx)))
                                                        (let ((sp_1375 (c99ds-expr ctx env sp_1373)))
                                                            (if sp_1375
                                                                (let ((sv_1376 (parse-ctx-res-val ctx)))
                                                                  (let ((sp_1377 (peg-ds:lit1 ctx sp_1375 #\) ")" "')'")))
                                                                      (if sp_1377
                                                                          (let ((sv_1378 (parse-ctx-res-val ctx)))
                                                                            (let ((sp_1379 (c99ds-ws ctx env sp_1377)))
                                                                                (if sp_1379
                                                                                    (let ((sv_1380 (parse-ctx-res-val ctx)))
                                                                                      (let ((sp_1381 (c99ds-stmt ctx env sp_1379)))
                                                                                          (if sp_1381
                                                                                              (let ((sv_1382 (parse-ctx-res-val ctx)))
                                                                                                (let ((sp_1383 (let ((opt_1385 (let ((sp_1386 (peg-ds:lit ctx sp_1381 "else" 4 #\e "'else'")))
                                                                                                                (if sp_1386
                                                                                                                    (let ((sv_1387 (parse-ctx-res-val ctx)))
                                                                                                                      (let ((sp_1388 (let ((pred_1390 (c99ds-ident_cont ctx env sp_1386)))
                                                                                                                                (if pred_1390
                                                                                                                                    #f
                                                                                                                                    (begin (parse-ctx-res-val-set! ctx #t) sp_1386)))))
                                                                                                                          (if sp_1388
                                                                                                                              (let ((sv_1389 (parse-ctx-res-val ctx)))
                                                                                                                                (let ((sp_1391 (c99ds-ws ctx env sp_1388)))
                                                                                                                                    (if sp_1391
                                                                                                                                        (let ((sv_1392 (parse-ctx-res-val ctx)))
                                                                                                                                          (let ((sp_1393 (c99ds-stmt ctx env sp_1391)))
                                                                                                                                              (if sp_1393
                                                                                                                                                  (let ((sv_1394 (parse-ctx-res-val ctx)))
                                                                                                                                                    (begin
                                                                                                                                                        (parse-ctx-res-val-set! ctx (list sv_1387 sv_1389 sv_1392 sv_1394))
                                                                                                                                                        sp_1393))
                                                                                                                                                  #f)))
                                                                                                                                        #f)))
                                                                                                                              #f)))
                                                                                                                    #f))))
                                                                                                          (if opt_1385
                                                                                                              opt_1385
                                                                                                              (begin (parse-ctx-res-val-set! ctx #f) sp_1381)))))
                                                                                                    (if sp_1383
                                                                                                        (let ((sv_1384 (parse-ctx-res-val ctx)))
                                                                                                          (begin
                                                                                                              (parse-ctx-res-val-set! ctx (list sv_1365 sv_1367 sv_1370 sv_1372 sv_1374 sv_1376 sv_1378 sv_1380 sv_1382 sv_1384))
                                                                                                              sp_1383))
                                                                                                        #f)))
                                                                                              #f)))
                                                                                    #f)))
                                                                          #f)))
                                                                #f)))
                                                      #f)))
                                            #f)))
                                  #f)))
                        #f)))
              #f))
      (let ((sp_1395 (peg-ds:lit ctx pos "switch" 6 #\s "'switch'")))
          (if sp_1395
              (let ((sv_1396 (parse-ctx-res-val ctx)))
                (let ((sp_1397 (let ((pred_1399 (c99ds-ident_cont ctx env sp_1395)))
                          (if pred_1399
                              #f
                              (begin (parse-ctx-res-val-set! ctx #t) sp_1395)))))
                    (if sp_1397
                        (let ((sv_1398 (parse-ctx-res-val ctx)))
                          (let ((sp_1400 (c99ds-ws ctx env sp_1397)))
                              (if sp_1400
                                  (let ((sv_1401 (parse-ctx-res-val ctx)))
                                    (let ((sp_1402 (peg-ds:lit1 ctx sp_1400 #\( "(" "'('")))
                                        (if sp_1402
                                            (let ((sv_1403 (parse-ctx-res-val ctx)))
                                              (let ((sp_1404 (c99ds-ws ctx env sp_1402)))
                                                  (if sp_1404
                                                      (let ((sv_1405 (parse-ctx-res-val ctx)))
                                                        (let ((sp_1406 (c99ds-expr ctx env sp_1404)))
                                                            (if sp_1406
                                                                (let ((sv_1407 (parse-ctx-res-val ctx)))
                                                                  (let ((sp_1408 (peg-ds:lit1 ctx sp_1406 #\) ")" "')'")))
                                                                      (if sp_1408
                                                                          (let ((sv_1409 (parse-ctx-res-val ctx)))
                                                                            (let ((sp_1410 (c99ds-ws ctx env sp_1408)))
                                                                                (if sp_1410
                                                                                    (let ((sv_1411 (parse-ctx-res-val ctx)))
                                                                                      (let ((sp_1412 (c99ds-stmt ctx env sp_1410)))
                                                                                          (if sp_1412
                                                                                              (let ((sv_1413 (parse-ctx-res-val ctx)))
                                                                                                (begin
                                                                                                    (parse-ctx-res-val-set! ctx (list sv_1396 sv_1398 sv_1401 sv_1403 sv_1405 sv_1407 sv_1409 sv_1411 sv_1413))
                                                                                                    sp_1412))
                                                                                              #f)))
                                                                                    #f)))
                                                                          #f)))
                                                                #f)))
                                                      #f)))
                                            #f)))
                                  #f)))
                        #f)))
              #f)))))
      (if rdec_1414
          (c99ds-decorate-rule 'selection_stmt ctx env pos rdec_1414 (parse-ctx-res-val ctx))
          #f)))))

;;; Rule: iteration_stmt [memo]
(define (c99ds-iteration_stmt ctx env pos)
  (peg-ds:rule-memo ctx 'iteration_stmt pos
    (lambda ()
      (let ((rdec_1500 (or
      (let ((sp_1415 (peg-ds:lit ctx pos "while" 5 #\w "'while'")))
          (if sp_1415
              (let ((sv_1416 (parse-ctx-res-val ctx)))
                (let ((sp_1417 (let ((pred_1419 (c99ds-ident_cont ctx env sp_1415)))
                          (if pred_1419
                              #f
                              (begin (parse-ctx-res-val-set! ctx #t) sp_1415)))))
                    (if sp_1417
                        (let ((sv_1418 (parse-ctx-res-val ctx)))
                          (let ((sp_1420 (c99ds-ws ctx env sp_1417)))
                              (if sp_1420
                                  (let ((sv_1421 (parse-ctx-res-val ctx)))
                                    (let ((sp_1422 (peg-ds:lit1 ctx sp_1420 #\( "(" "'('")))
                                        (if sp_1422
                                            (let ((sv_1423 (parse-ctx-res-val ctx)))
                                              (let ((sp_1424 (c99ds-ws ctx env sp_1422)))
                                                  (if sp_1424
                                                      (let ((sv_1425 (parse-ctx-res-val ctx)))
                                                        (let ((sp_1426 (c99ds-expr ctx env sp_1424)))
                                                            (if sp_1426
                                                                (let ((sv_1427 (parse-ctx-res-val ctx)))
                                                                  (let ((sp_1428 (peg-ds:lit1 ctx sp_1426 #\) ")" "')'")))
                                                                      (if sp_1428
                                                                          (let ((sv_1429 (parse-ctx-res-val ctx)))
                                                                            (let ((sp_1430 (c99ds-ws ctx env sp_1428)))
                                                                                (if sp_1430
                                                                                    (let ((sv_1431 (parse-ctx-res-val ctx)))
                                                                                      (let ((sp_1432 (c99ds-stmt ctx env sp_1430)))
                                                                                          (if sp_1432
                                                                                              (let ((sv_1433 (parse-ctx-res-val ctx)))
                                                                                                (begin
                                                                                                    (parse-ctx-res-val-set! ctx (list sv_1416 sv_1418 sv_1421 sv_1423 sv_1425 sv_1427 sv_1429 sv_1431 sv_1433))
                                                                                                    sp_1432))
                                                                                              #f)))
                                                                                    #f)))
                                                                          #f)))
                                                                #f)))
                                                      #f)))
                                            #f)))
                                  #f)))
                        #f)))
              #f))
      (let ((sp_1434 (peg-ds:lit ctx pos "do" 2 #\d "'do'")))
          (if sp_1434
              (let ((sv_1435 (parse-ctx-res-val ctx)))
                (let ((sp_1436 (let ((pred_1438 (c99ds-ident_cont ctx env sp_1434)))
                          (if pred_1438
                              #f
                              (begin (parse-ctx-res-val-set! ctx #t) sp_1434)))))
                    (if sp_1436
                        (let ((sv_1437 (parse-ctx-res-val ctx)))
                          (let ((sp_1439 (c99ds-ws ctx env sp_1436)))
                              (if sp_1439
                                  (let ((sv_1440 (parse-ctx-res-val ctx)))
                                    (let ((sp_1441 (c99ds-stmt ctx env sp_1439)))
                                        (if sp_1441
                                            (let ((sv_1442 (parse-ctx-res-val ctx)))
                                              (let ((sp_1443 (peg-ds:lit ctx sp_1441 "while" 5 #\w "'while'")))
                                                  (if sp_1443
                                                      (let ((sv_1444 (parse-ctx-res-val ctx)))
                                                        (let ((sp_1445 (let ((pred_1447 (c99ds-ident_cont ctx env sp_1443)))
                                                                  (if pred_1447
                                                                      #f
                                                                      (begin (parse-ctx-res-val-set! ctx #t) sp_1443)))))
                                                            (if sp_1445
                                                                (let ((sv_1446 (parse-ctx-res-val ctx)))
                                                                  (let ((sp_1448 (c99ds-ws ctx env sp_1445)))
                                                                      (if sp_1448
                                                                          (let ((sv_1449 (parse-ctx-res-val ctx)))
                                                                            (let ((sp_1450 (peg-ds:lit1 ctx sp_1448 #\( "(" "'('")))
                                                                                (if sp_1450
                                                                                    (let ((sv_1451 (parse-ctx-res-val ctx)))
                                                                                      (let ((sp_1452 (c99ds-ws ctx env sp_1450)))
                                                                                          (if sp_1452
                                                                                              (let ((sv_1453 (parse-ctx-res-val ctx)))
                                                                                                (let ((sp_1454 (c99ds-expr ctx env sp_1452)))
                                                                                                    (if sp_1454
                                                                                                        (let ((sv_1455 (parse-ctx-res-val ctx)))
                                                                                                          (let ((sp_1456 (peg-ds:lit1 ctx sp_1454 #\) ")" "')'")))
                                                                                                              (if sp_1456
                                                                                                                  (let ((sv_1457 (parse-ctx-res-val ctx)))
                                                                                                                    (let ((sp_1458 (c99ds-ws ctx env sp_1456)))
                                                                                                                        (if sp_1458
                                                                                                                            (let ((sv_1459 (parse-ctx-res-val ctx)))
                                                                                                                              (let ((sp_1460 (peg-ds:lit1 ctx sp_1458 #\; ";" "';'")))
                                                                                                                                  (if sp_1460
                                                                                                                                      (let ((sv_1461 (parse-ctx-res-val ctx)))
                                                                                                                                        (let ((sp_1462 (c99ds-ws ctx env sp_1460)))
                                                                                                                                            (if sp_1462
                                                                                                                                                (let ((sv_1463 (parse-ctx-res-val ctx)))
                                                                                                                                                  (begin
                                                                                                                                                      (parse-ctx-res-val-set! ctx (list sv_1435 sv_1437 sv_1440 sv_1442 sv_1444 sv_1446 sv_1449 sv_1451 sv_1453 sv_1455 sv_1457 sv_1459 sv_1461 sv_1463))
                                                                                                                                                      sp_1462))
                                                                                                                                                #f)))
                                                                                                                                      #f)))
                                                                                                                            #f)))
                                                                                                                  #f)))
                                                                                                        #f)))
                                                                                              #f)))
                                                                                    #f)))
                                                                          #f)))
                                                                #f)))
                                                      #f)))
                                            #f)))
                                  #f)))
                        #f)))
              #f))
      (let ((sp_1464 (peg-ds:lit ctx pos "for" 3 #\f "'for'")))
          (if sp_1464
              (let ((sv_1465 (parse-ctx-res-val ctx)))
                (let ((sp_1466 (let ((pred_1468 (c99ds-ident_cont ctx env sp_1464)))
                          (if pred_1468
                              #f
                              (begin (parse-ctx-res-val-set! ctx #t) sp_1464)))))
                    (if sp_1466
                        (let ((sv_1467 (parse-ctx-res-val ctx)))
                          (let ((sp_1469 (c99ds-ws ctx env sp_1466)))
                              (if sp_1469
                                  (let ((sv_1470 (parse-ctx-res-val ctx)))
                                    (let ((sp_1471 (peg-ds:lit1 ctx sp_1469 #\( "(" "'('")))
                                        (if sp_1471
                                            (let ((sv_1472 (parse-ctx-res-val ctx)))
                                              (let ((sp_1473 (c99ds-ws ctx env sp_1471)))
                                                  (if sp_1473
                                                      (let ((sv_1474 (parse-ctx-res-val ctx)))
                                                        (let ((sp_1475 (or
                                                                  (c99ds-declaration ctx env sp_1473)
                                                                  (let ((sp_1477 (let ((opt_1479 (c99ds-expr ctx env sp_1473)))
                                                                            (if opt_1479
                                                                                opt_1479
                                                                                (begin (parse-ctx-res-val-set! ctx #f) sp_1473)))))
                                                                      (if sp_1477
                                                                          (let ((sv_1478 (parse-ctx-res-val ctx)))
                                                                            (let ((sp_1480 (peg-ds:lit1 ctx sp_1477 #\; ";" "';'")))
                                                                                (if sp_1480
                                                                                    (let ((sv_1481 (parse-ctx-res-val ctx)))
                                                                                      (let ((sp_1482 (c99ds-ws ctx env sp_1480)))
                                                                                          (if sp_1482
                                                                                              (let ((sv_1483 (parse-ctx-res-val ctx)))
                                                                                                (begin
                                                                                                    (parse-ctx-res-val-set! ctx (list sv_1478 sv_1481 sv_1483))
                                                                                                    sp_1482))
                                                                                              #f)))
                                                                                    #f)))
                                                                          #f)))))
                                                            (if sp_1475
                                                                (let ((sv_1476 (parse-ctx-res-val ctx)))
                                                                  (let ((sp_1484 (let ((opt_1486 (c99ds-expr ctx env sp_1475)))
                                                                            (if opt_1486
                                                                                opt_1486
                                                                                (begin (parse-ctx-res-val-set! ctx #f) sp_1475)))))
                                                                      (if sp_1484
                                                                          (let ((sv_1485 (parse-ctx-res-val ctx)))
                                                                            (let ((sp_1487 (peg-ds:lit1 ctx sp_1484 #\; ";" "';'")))
                                                                                (if sp_1487
                                                                                    (let ((sv_1488 (parse-ctx-res-val ctx)))
                                                                                      (let ((sp_1489 (c99ds-ws ctx env sp_1487)))
                                                                                          (if sp_1489
                                                                                              (let ((sv_1490 (parse-ctx-res-val ctx)))
                                                                                                (let ((sp_1491 (let ((opt_1493 (c99ds-expr ctx env sp_1489)))
                                                                                                          (if opt_1493
                                                                                                              opt_1493
                                                                                                              (begin (parse-ctx-res-val-set! ctx #f) sp_1489)))))
                                                                                                    (if sp_1491
                                                                                                        (let ((sv_1492 (parse-ctx-res-val ctx)))
                                                                                                          (let ((sp_1494 (peg-ds:lit1 ctx sp_1491 #\) ")" "')'")))
                                                                                                              (if sp_1494
                                                                                                                  (let ((sv_1495 (parse-ctx-res-val ctx)))
                                                                                                                    (let ((sp_1496 (c99ds-ws ctx env sp_1494)))
                                                                                                                        (if sp_1496
                                                                                                                            (let ((sv_1497 (parse-ctx-res-val ctx)))
                                                                                                                              (let ((sp_1498 (c99ds-stmt ctx env sp_1496)))
                                                                                                                                  (if sp_1498
                                                                                                                                      (let ((sv_1499 (parse-ctx-res-val ctx)))
                                                                                                                                        (begin
                                                                                                                                            (parse-ctx-res-val-set! ctx (list sv_1465 sv_1467 sv_1470 sv_1472 sv_1474 sv_1476 sv_1485 sv_1488 sv_1490 sv_1492 sv_1495 sv_1497 sv_1499))
                                                                                                                                            sp_1498))
                                                                                                                                      #f)))
                                                                                                                            #f)))
                                                                                                                  #f)))
                                                                                                        #f)))
                                                                                              #f)))
                                                                                    #f)))
                                                                          #f)))
                                                                #f)))
                                                      #f)))
                                            #f)))
                                  #f)))
                        #f)))
              #f)))))
      (if rdec_1500
          (c99ds-decorate-rule 'iteration_stmt ctx env pos rdec_1500 (parse-ctx-res-val ctx))
          #f)))))

;;; Rule: jump_stmt [memo]
(define (c99ds-jump_stmt ctx env pos)
  (peg-ds:rule-memo ctx 'jump_stmt pos
    (lambda ()
      (let ((rdec_1552 (or
      (let ((sp_1501 (peg-ds:lit ctx pos "goto" 4 #\g "'goto'")))
          (if sp_1501
              (let ((sv_1502 (parse-ctx-res-val ctx)))
                (let ((sp_1503 (let ((pred_1505 (c99ds-ident_cont ctx env sp_1501)))
                          (if pred_1505
                              #f
                              (begin (parse-ctx-res-val-set! ctx #t) sp_1501)))))
                    (if sp_1503
                        (let ((sv_1504 (parse-ctx-res-val ctx)))
                          (let ((sp_1506 (c99ds-ws ctx env sp_1503)))
                              (if sp_1506
                                  (let ((sv_1507 (parse-ctx-res-val ctx)))
                                    (let ((sp_1508 (c99ds-identifier ctx env sp_1506)))
                                        (if sp_1508
                                            (let ((sv_1509 (parse-ctx-res-val ctx)))
                                              (let ((sp_1510 (c99ds-ws ctx env sp_1508)))
                                                  (if sp_1510
                                                      (let ((sv_1511 (parse-ctx-res-val ctx)))
                                                        (let ((sp_1512 (peg-ds:lit1 ctx sp_1510 #\; ";" "';'")))
                                                            (if sp_1512
                                                                (let ((sv_1513 (parse-ctx-res-val ctx)))
                                                                  (let ((sp_1514 (c99ds-ws ctx env sp_1512)))
                                                                      (if sp_1514
                                                                          (let ((sv_1515 (parse-ctx-res-val ctx)))
                                                                            (begin
                                                                                (parse-ctx-res-val-set! ctx (list sv_1502 sv_1504 sv_1507 sv_1509 sv_1511 sv_1513 sv_1515))
                                                                                sp_1514))
                                                                          #f)))
                                                                #f)))
                                                      #f)))
                                            #f)))
                                  #f)))
                        #f)))
              #f))
      (let ((sp_1516 (peg-ds:lit ctx pos "continue" 8 #\c "'continue'")))
          (if sp_1516
              (let ((sv_1517 (parse-ctx-res-val ctx)))
                (let ((sp_1518 (let ((pred_1520 (c99ds-ident_cont ctx env sp_1516)))
                          (if pred_1520
                              #f
                              (begin (parse-ctx-res-val-set! ctx #t) sp_1516)))))
                    (if sp_1518
                        (let ((sv_1519 (parse-ctx-res-val ctx)))
                          (let ((sp_1521 (c99ds-ws ctx env sp_1518)))
                              (if sp_1521
                                  (let ((sv_1522 (parse-ctx-res-val ctx)))
                                    (let ((sp_1523 (peg-ds:lit1 ctx sp_1521 #\; ";" "';'")))
                                        (if sp_1523
                                            (let ((sv_1524 (parse-ctx-res-val ctx)))
                                              (let ((sp_1525 (c99ds-ws ctx env sp_1523)))
                                                  (if sp_1525
                                                      (let ((sv_1526 (parse-ctx-res-val ctx)))
                                                        (begin
                                                            (parse-ctx-res-val-set! ctx (list sv_1517 sv_1519 sv_1522 sv_1524 sv_1526))
                                                            sp_1525))
                                                      #f)))
                                            #f)))
                                  #f)))
                        #f)))
              #f))
      (let ((sp_1527 (peg-ds:lit ctx pos "break" 5 #\b "'break'")))
          (if sp_1527
              (let ((sv_1528 (parse-ctx-res-val ctx)))
                (let ((sp_1529 (let ((pred_1531 (c99ds-ident_cont ctx env sp_1527)))
                          (if pred_1531
                              #f
                              (begin (parse-ctx-res-val-set! ctx #t) sp_1527)))))
                    (if sp_1529
                        (let ((sv_1530 (parse-ctx-res-val ctx)))
                          (let ((sp_1532 (c99ds-ws ctx env sp_1529)))
                              (if sp_1532
                                  (let ((sv_1533 (parse-ctx-res-val ctx)))
                                    (let ((sp_1534 (peg-ds:lit1 ctx sp_1532 #\; ";" "';'")))
                                        (if sp_1534
                                            (let ((sv_1535 (parse-ctx-res-val ctx)))
                                              (let ((sp_1536 (c99ds-ws ctx env sp_1534)))
                                                  (if sp_1536
                                                      (let ((sv_1537 (parse-ctx-res-val ctx)))
                                                        (begin
                                                            (parse-ctx-res-val-set! ctx (list sv_1528 sv_1530 sv_1533 sv_1535 sv_1537))
                                                            sp_1536))
                                                      #f)))
                                            #f)))
                                  #f)))
                        #f)))
              #f))
      (let ((sp_1538 (peg-ds:lit ctx pos "return" 6 #\r "'return'")))
          (if sp_1538
              (let ((sv_1539 (parse-ctx-res-val ctx)))
                (let ((sp_1540 (let ((pred_1542 (c99ds-ident_cont ctx env sp_1538)))
                          (if pred_1542
                              #f
                              (begin (parse-ctx-res-val-set! ctx #t) sp_1538)))))
                    (if sp_1540
                        (let ((sv_1541 (parse-ctx-res-val ctx)))
                          (let ((sp_1543 (c99ds-ws ctx env sp_1540)))
                              (if sp_1543
                                  (let ((sv_1544 (parse-ctx-res-val ctx)))
                                    (let ((sp_1545 (let ((opt_1547 (c99ds-expr ctx env sp_1543)))
                                              (if opt_1547
                                                  opt_1547
                                                  (begin (parse-ctx-res-val-set! ctx #f) sp_1543)))))
                                        (if sp_1545
                                            (let ((sv_1546 (parse-ctx-res-val ctx)))
                                              (let ((sp_1548 (peg-ds:lit1 ctx sp_1545 #\; ";" "';'")))
                                                  (if sp_1548
                                                      (let ((sv_1549 (parse-ctx-res-val ctx)))
                                                        (let ((sp_1550 (c99ds-ws ctx env sp_1548)))
                                                            (if sp_1550
                                                                (let ((sv_1551 (parse-ctx-res-val ctx)))
                                                                  (begin
                                                                      (parse-ctx-res-val-set! ctx (list sv_1539 sv_1541 sv_1544 sv_1546 sv_1549 sv_1551))
                                                                      sp_1550))
                                                                #f)))
                                                      #f)))
                                            #f)))
                                  #f)))
                        #f)))
              #f)))))
      (if rdec_1552
          (c99ds-decorate-rule 'jump_stmt ctx env pos rdec_1552 (parse-ctx-res-val ctx))
          #f)))))

;;; Rule: expr [memo]
(define (c99ds-expr ctx env pos)
  (peg-ds:rule-memo ctx 'expr pos
    (lambda ()
      (let ((rdec_1569 (let ((sp_1553 (let ((np_1555 (c99ds-assignment_expr ctx env pos)))
            (if np_1555
                (begin
                  (parse-ctx-res-val-set! ctx (cons 'first (parse-ctx-res-val ctx)))
                  np_1555)
                #f))))
      (if sp_1553
          (let ((sv_1554 (parse-ctx-res-val ctx)))
            (let ((sp_1556 (let ((np_1558 (let rloop_1559 ((rcur_1560 sp_1553) (racc_1561 '()))
                            (let ((rnext_1562 (let ((sp_1563 (peg-ds:lit1 ctx rcur_1560 #\, "," "','")))
                                  (if sp_1563
                                      (let ((sv_1564 (parse-ctx-res-val ctx)))
                                        (let ((sp_1565 (c99ds-ws ctx env sp_1563)))
                                            (if sp_1565
                                                (let ((sv_1566 (parse-ctx-res-val ctx)))
                                                  (let ((sp_1567 (c99ds-assignment_expr ctx env sp_1565)))
                                                      (if sp_1567
                                                          (let ((sv_1568 (parse-ctx-res-val ctx)))
                                                            (begin
                                                                (parse-ctx-res-val-set! ctx (list sv_1564 sv_1566 sv_1568))
                                                                sp_1567))
                                                          #f)))
                                                #f)))
                                      #f))))
                              (if (and rnext_1562 (> rnext_1562 rcur_1560))
                                  (rloop_1559 rnext_1562 (cons (parse-ctx-res-val ctx) racc_1561))
                                  (begin (parse-ctx-res-val-set! ctx (reverse racc_1561)) rcur_1560))))))
                      (if np_1558
                          (begin
                            (parse-ctx-res-val-set! ctx (cons 'rest (parse-ctx-res-val ctx)))
                            np_1558)
                          #f))))
                (if sp_1556
                    (let ((sv_1557 (parse-ctx-res-val ctx)))
                      (begin
                          (parse-ctx-res-val-set! ctx (list sv_1554 sv_1557))
                          sp_1556))
                    #f)))
          #f))))
      (if rdec_1569
          (c99ds-decorate-rule 'expr ctx env pos rdec_1569 (parse-ctx-res-val ctx))
          #f)))))

;;; Rule: assignment_expr [memo]
(define (c99ds-assignment_expr ctx env pos)
  (peg-ds:rule-memo ctx 'assignment_expr pos
    (lambda ()
      (let ((rdec_1578 (or
      (let ((sp_1570 (c99ds-unary_expr ctx env pos)))
          (if sp_1570
              (let ((sv_1571 (parse-ctx-res-val ctx)))
                (let ((sp_1572 (c99ds-assignment_operator ctx env sp_1570)))
                    (if sp_1572
                        (let ((sv_1573 (parse-ctx-res-val ctx)))
                          (let ((sp_1574 (c99ds-ws ctx env sp_1572)))
                              (if sp_1574
                                  (let ((sv_1575 (parse-ctx-res-val ctx)))
                                    (let ((sp_1576 (c99ds-assignment_expr ctx env sp_1574)))
                                        (if sp_1576
                                            (let ((sv_1577 (parse-ctx-res-val ctx)))
                                              (begin
                                                  (parse-ctx-res-val-set! ctx (list sv_1571 sv_1573 sv_1575 sv_1577))
                                                  sp_1576))
                                            #f)))
                                  #f)))
                        #f)))
              #f))
      (c99ds-conditional_expr ctx env pos))))
      (if rdec_1578
          (c99ds-decorate-rule 'assignment_expr ctx env pos rdec_1578 (parse-ctx-res-val ctx))
          #f)))))

;;; Rule: assignment_operator [bare]
(define (c99ds-assignment_operator ctx env pos)
  (let ((rdec_1584 (or
      (let ((sp_1579 (peg-ds:lit1 ctx pos #\= "=" "'='")))
          (if sp_1579
              (let ((sv_1580 (parse-ctx-res-val ctx)))
                (let ((sp_1581 (let ((pred_1583 (peg-ds:lit1 ctx sp_1579 #\= "=" "'='")))
                          (if pred_1583
                              #f
                              (begin (parse-ctx-res-val-set! ctx #t) sp_1579)))))
                    (if sp_1581
                        (let ((sv_1582 (parse-ctx-res-val ctx)))
                          (begin
                              (parse-ctx-res-val-set! ctx (list sv_1580 sv_1582))
                              sp_1581))
                        #f)))
              #f))
      (peg-ds:lit ctx pos "*=" 2 #\* "'*='")
      (peg-ds:lit ctx pos "/=" 2 #\/ "'/='")
      (peg-ds:lit ctx pos "%=" 2 #\% "'%='")
      (peg-ds:lit ctx pos "+=" 2 #\+ "'+='")
      (peg-ds:lit ctx pos "-=" 2 #\- "'-='")
      (peg-ds:lit ctx pos "<<=" 3 #\< "'<<='")
      (peg-ds:lit ctx pos ">>=" 3 #\> "'>>='")
      (peg-ds:lit ctx pos "&=" 2 #\& "'&='")
      (peg-ds:lit ctx pos "^=" 2 #\^ "'^='")
      (peg-ds:lit ctx pos "|=" 2 #\| "'|='"))))
      (if rdec_1584
          (c99ds-decorate-rule 'assignment_operator ctx env pos rdec_1584 (parse-ctx-res-val ctx))
          #f)))

;;; Rule: conditional_expr [memo]
(define (c99ds-conditional_expr ctx env pos)
  (peg-ds:rule-memo ctx 'conditional_expr pos
    (lambda ()
      (let ((rdec_1602 (let ((sp_1585 (c99ds-logical_or_expr ctx env pos)))
      (if sp_1585
          (let ((sv_1586 (parse-ctx-res-val ctx)))
            (let ((sp_1587 (let ((opt_1589 (let ((sp_1590 (peg-ds:lit1 ctx sp_1585 #\? "?" "'?'")))
                            (if sp_1590
                                (let ((sv_1591 (parse-ctx-res-val ctx)))
                                  (let ((sp_1592 (c99ds-ws ctx env sp_1590)))
                                      (if sp_1592
                                          (let ((sv_1593 (parse-ctx-res-val ctx)))
                                            (let ((sp_1594 (c99ds-expr ctx env sp_1592)))
                                                (if sp_1594
                                                    (let ((sv_1595 (parse-ctx-res-val ctx)))
                                                      (let ((sp_1596 (peg-ds:lit1 ctx sp_1594 #\: ":" "':'")))
                                                          (if sp_1596
                                                              (let ((sv_1597 (parse-ctx-res-val ctx)))
                                                                (let ((sp_1598 (c99ds-ws ctx env sp_1596)))
                                                                    (if sp_1598
                                                                        (let ((sv_1599 (parse-ctx-res-val ctx)))
                                                                          (let ((sp_1600 (c99ds-conditional_expr ctx env sp_1598)))
                                                                              (if sp_1600
                                                                                  (let ((sv_1601 (parse-ctx-res-val ctx)))
                                                                                    (begin
                                                                                        (parse-ctx-res-val-set! ctx (list sv_1591 sv_1593 sv_1595 sv_1597 sv_1599 sv_1601))
                                                                                        sp_1600))
                                                                                  #f)))
                                                                        #f)))
                                                              #f)))
                                                    #f)))
                                          #f)))
                                #f))))
                      (if opt_1589
                          opt_1589
                          (begin (parse-ctx-res-val-set! ctx #f) sp_1585)))))
                (if sp_1587
                    (let ((sv_1588 (parse-ctx-res-val ctx)))
                      (begin
                          (parse-ctx-res-val-set! ctx (list sv_1586 sv_1588))
                          sp_1587))
                    #f)))
          #f))))
      (if rdec_1602
          (c99ds-decorate-rule 'conditional_expr ctx env pos rdec_1602 (parse-ctx-res-val ctx))
          #f)))))

;;; Rule: constant_expr [memo]
(define (c99ds-constant_expr ctx env pos)
  (peg-ds:rule-memo ctx 'constant_expr pos
    (lambda ()
      (c99ds-conditional_expr ctx env pos))))

;;; Rule: logical_or_expr [memo]
(define (c99ds-logical_or_expr ctx env pos)
  (peg-ds:rule-memo ctx 'logical_or_expr pos
    (lambda ()
      (c99ds-pratt-binop ctx env pos 1))))

;;; Rule: logical_and_expr [memo]
(define (c99ds-logical_and_expr ctx env pos)
  (peg-ds:rule-memo ctx 'logical_and_expr pos
    (lambda ()
      (c99ds-pratt-binop ctx env pos 2))))

;;; Rule: inclusive_or_expr [memo]
(define (c99ds-inclusive_or_expr ctx env pos)
  (peg-ds:rule-memo ctx 'inclusive_or_expr pos
    (lambda ()
      (c99ds-pratt-binop ctx env pos 3))))

;;; Rule: exclusive_or_expr [memo]
(define (c99ds-exclusive_or_expr ctx env pos)
  (peg-ds:rule-memo ctx 'exclusive_or_expr pos
    (lambda ()
      (c99ds-pratt-binop ctx env pos 4))))

;;; Rule: and_expr [memo]
(define (c99ds-and_expr ctx env pos)
  (peg-ds:rule-memo ctx 'and_expr pos
    (lambda ()
      (c99ds-pratt-binop ctx env pos 5))))

;;; Rule: equality_expr [memo]
(define (c99ds-equality_expr ctx env pos)
  (peg-ds:rule-memo ctx 'equality_expr pos
    (lambda ()
      (c99ds-pratt-binop ctx env pos 6))))

;;; Rule: relational_expr [memo]
(define (c99ds-relational_expr ctx env pos)
  (peg-ds:rule-memo ctx 'relational_expr pos
    (lambda ()
      (c99ds-pratt-binop ctx env pos 7))))

;;; Rule: shift_expr [memo]
(define (c99ds-shift_expr ctx env pos)
  (peg-ds:rule-memo ctx 'shift_expr pos
    (lambda ()
      (c99ds-pratt-binop ctx env pos 8))))

;;; Rule: additive_expr [memo]
(define (c99ds-additive_expr ctx env pos)
  (peg-ds:rule-memo ctx 'additive_expr pos
    (lambda ()
      (c99ds-pratt-binop ctx env pos 9))))

;;; Rule: multiplicative_expr [memo]
(define (c99ds-multiplicative_expr ctx env pos)
  (peg-ds:rule-memo ctx 'multiplicative_expr pos
    (lambda ()
      (c99ds-pratt-binop ctx env pos 10))))

;;; Rule: cast_expr [lr]
(define (c99ds-cast_expr ctx env pos)
  (peg-ds:rule-lr ctx 'cast_expr pos
    (lambda ()
      (let ((rdec_1618 (or
      (let ((sp_1603 (peg-ds:lit1 ctx pos #\( "(" "'('")))
          (if sp_1603
              (let ((sv_1604 (parse-ctx-res-val ctx)))
                (let ((sp_1605 (c99ds-ws ctx env sp_1603)))
                    (if sp_1605
                        (let ((sv_1606 (parse-ctx-res-val ctx)))
                          (let ((sp_1607 (c99ds-type_name ctx env sp_1605)))
                              (if sp_1607
                                  (let ((sv_1608 (parse-ctx-res-val ctx)))
                                    (let ((sp_1609 (peg-ds:lit1 ctx sp_1607 #\) ")" "')'")))
                                        (if sp_1609
                                            (let ((sv_1610 (parse-ctx-res-val ctx)))
                                              (let ((sp_1611 (c99ds-ws ctx env sp_1609)))
                                                  (if sp_1611
                                                      (let ((sv_1612 (parse-ctx-res-val ctx)))
                                                        (let ((sp_1613 (let ((pred_1615 (peg-ds:lit1 ctx sp_1611 #\{ "{" "'{'")))
                                                                  (if pred_1615
                                                                      #f
                                                                      (begin (parse-ctx-res-val-set! ctx #t) sp_1611)))))
                                                            (if sp_1613
                                                                (let ((sv_1614 (parse-ctx-res-val ctx)))
                                                                  (let ((sp_1616 (c99ds-cast_expr ctx env sp_1613)))
                                                                      (if sp_1616
                                                                          (let ((sv_1617 (parse-ctx-res-val ctx)))
                                                                            (begin
                                                                                (parse-ctx-res-val-set! ctx (list sv_1604 sv_1606 sv_1608 sv_1610 sv_1612 sv_1614 sv_1617))
                                                                                sp_1616))
                                                                          #f)))
                                                                #f)))
                                                      #f)))
                                            #f)))
                                  #f)))
                        #f)))
              #f))
      (c99ds-unary_expr ctx env pos))))
      (if rdec_1618
          (c99ds-decorate-rule 'cast_expr ctx env pos rdec_1618 (parse-ctx-res-val ctx))
          #f)))))

;;; Rule: unary_expr [lr]
(define (c99ds-unary_expr ctx env pos)
  (peg-ds:rule-lr ctx 'unary_expr pos
    (lambda ()
      (let ((rdec_1721 (or
      (let ((sp_1619 (or
                (peg-ds:lit ctx pos "++" 2 #\+ "'++'")
                (peg-ds:lit ctx pos "--" 2 #\- "'--'"))))
          (if sp_1619
              (let ((sv_1620 (parse-ctx-res-val ctx)))
                (let ((sp_1621 (c99ds-ws ctx env sp_1619)))
                    (if sp_1621
                        (let ((sv_1622 (parse-ctx-res-val ctx)))
                          (let ((sp_1623 (c99ds-unary_expr ctx env sp_1621)))
                              (if sp_1623
                                  (let ((sv_1624 (parse-ctx-res-val ctx)))
                                    (begin
                                        (parse-ctx-res-val-set! ctx (list sv_1620 sv_1622 sv_1624))
                                        sp_1623))
                                  #f)))
                        #f)))
              #f))
      (let ((sp_1625 (c99ds-unary_operator ctx env pos)))
          (if sp_1625
              (let ((sv_1626 (parse-ctx-res-val ctx)))
                (let ((sp_1627 (c99ds-ws ctx env sp_1625)))
                    (if sp_1627
                        (let ((sv_1628 (parse-ctx-res-val ctx)))
                          (let ((sp_1629 (c99ds-cast_expr ctx env sp_1627)))
                              (if sp_1629
                                  (let ((sv_1630 (parse-ctx-res-val ctx)))
                                    (begin
                                        (parse-ctx-res-val-set! ctx (list sv_1626 sv_1628 sv_1630))
                                        sp_1629))
                                  #f)))
                        #f)))
              #f))
      (let ((sp_1631 (peg-ds:lit ctx pos "sizeof" 6 #\s "'sizeof'")))
          (if sp_1631
              (let ((sv_1632 (parse-ctx-res-val ctx)))
                (let ((sp_1633 (let ((pred_1635 (c99ds-ident_cont ctx env sp_1631)))
                          (if pred_1635
                              #f
                              (begin (parse-ctx-res-val-set! ctx #t) sp_1631)))))
                    (if sp_1633
                        (let ((sv_1634 (parse-ctx-res-val ctx)))
                          (let ((sp_1636 (c99ds-ws ctx env sp_1633)))
                              (if sp_1636
                                  (let ((sv_1637 (parse-ctx-res-val ctx)))
                                    (let ((sp_1638 (peg-ds:lit1 ctx sp_1636 #\( "(" "'('")))
                                        (if sp_1638
                                            (let ((sv_1639 (parse-ctx-res-val ctx)))
                                              (let ((sp_1640 (c99ds-ws ctx env sp_1638)))
                                                  (if sp_1640
                                                      (let ((sv_1641 (parse-ctx-res-val ctx)))
                                                        (let ((sp_1642 (c99ds-type_name ctx env sp_1640)))
                                                            (if sp_1642
                                                                (let ((sv_1643 (parse-ctx-res-val ctx)))
                                                                  (let ((sp_1644 (peg-ds:lit1 ctx sp_1642 #\) ")" "')'")))
                                                                      (if sp_1644
                                                                          (let ((sv_1645 (parse-ctx-res-val ctx)))
                                                                            (let ((sp_1646 (c99ds-ws ctx env sp_1644)))
                                                                                (if sp_1646
                                                                                    (let ((sv_1647 (parse-ctx-res-val ctx)))
                                                                                      (let ((sp_1648 (let ((pred_1650 (peg-ds:lit1 ctx sp_1646 #\{ "{" "'{'")))
                                                                                                (if pred_1650
                                                                                                    #f
                                                                                                    (begin (parse-ctx-res-val-set! ctx #t) sp_1646)))))
                                                                                          (if sp_1648
                                                                                              (let ((sv_1649 (parse-ctx-res-val ctx)))
                                                                                                (begin
                                                                                                    (parse-ctx-res-val-set! ctx (list sv_1632 sv_1634 sv_1637 sv_1639 sv_1641 sv_1643 sv_1645 sv_1647 sv_1649))
                                                                                                    sp_1648))
                                                                                              #f)))
                                                                                    #f)))
                                                                          #f)))
                                                                #f)))
                                                      #f)))
                                            #f)))
                                  #f)))
                        #f)))
              #f))
      (let ((sp_1651 (peg-ds:lit ctx pos "sizeof" 6 #\s "'sizeof'")))
          (if sp_1651
              (let ((sv_1652 (parse-ctx-res-val ctx)))
                (let ((sp_1653 (let ((pred_1655 (c99ds-ident_cont ctx env sp_1651)))
                          (if pred_1655
                              #f
                              (begin (parse-ctx-res-val-set! ctx #t) sp_1651)))))
                    (if sp_1653
                        (let ((sv_1654 (parse-ctx-res-val ctx)))
                          (let ((sp_1656 (c99ds-ws ctx env sp_1653)))
                              (if sp_1656
                                  (let ((sv_1657 (parse-ctx-res-val ctx)))
                                    (let ((sp_1658 (c99ds-unary_expr ctx env sp_1656)))
                                        (if sp_1658
                                            (let ((sv_1659 (parse-ctx-res-val ctx)))
                                              (begin
                                                  (parse-ctx-res-val-set! ctx (list sv_1652 sv_1654 sv_1657 sv_1659))
                                                  sp_1658))
                                            #f)))
                                  #f)))
                        #f)))
              #f))
      (let ((sp_1660 (or
                (peg-ds:lit ctx pos "_Alignof" 8 #\_ "'_Alignof'")
                (peg-ds:lit ctx pos "__alignof__" 11 #\_ "'__alignof__'")
                (peg-ds:lit ctx pos "__alignof" 9 #\_ "'__alignof'"))))
          (if sp_1660
              (let ((sv_1661 (parse-ctx-res-val ctx)))
                (let ((sp_1662 (let ((pred_1664 (c99ds-ident_cont ctx env sp_1660)))
                          (if pred_1664
                              #f
                              (begin (parse-ctx-res-val-set! ctx #t) sp_1660)))))
                    (if sp_1662
                        (let ((sv_1663 (parse-ctx-res-val ctx)))
                          (let ((sp_1665 (c99ds-ws ctx env sp_1662)))
                              (if sp_1665
                                  (let ((sv_1666 (parse-ctx-res-val ctx)))
                                    (let ((sp_1667 (peg-ds:lit1 ctx sp_1665 #\( "(" "'('")))
                                        (if sp_1667
                                            (let ((sv_1668 (parse-ctx-res-val ctx)))
                                              (let ((sp_1669 (c99ds-ws ctx env sp_1667)))
                                                  (if sp_1669
                                                      (let ((sv_1670 (parse-ctx-res-val ctx)))
                                                        (let ((sp_1671 (c99ds-type_name ctx env sp_1669)))
                                                            (if sp_1671
                                                                (let ((sv_1672 (parse-ctx-res-val ctx)))
                                                                  (let ((sp_1673 (peg-ds:lit1 ctx sp_1671 #\) ")" "')'")))
                                                                      (if sp_1673
                                                                          (let ((sv_1674 (parse-ctx-res-val ctx)))
                                                                            (let ((sp_1675 (c99ds-ws ctx env sp_1673)))
                                                                                (if sp_1675
                                                                                    (let ((sv_1676 (parse-ctx-res-val ctx)))
                                                                                      (let ((sp_1677 (let ((pred_1679 (peg-ds:lit1 ctx sp_1675 #\{ "{" "'{'")))
                                                                                                (if pred_1679
                                                                                                    #f
                                                                                                    (begin (parse-ctx-res-val-set! ctx #t) sp_1675)))))
                                                                                          (if sp_1677
                                                                                              (let ((sv_1678 (parse-ctx-res-val ctx)))
                                                                                                (begin
                                                                                                    (parse-ctx-res-val-set! ctx (list sv_1661 sv_1663 sv_1666 sv_1668 sv_1670 sv_1672 sv_1674 sv_1676 sv_1678))
                                                                                                    sp_1677))
                                                                                              #f)))
                                                                                    #f)))
                                                                          #f)))
                                                                #f)))
                                                      #f)))
                                            #f)))
                                  #f)))
                        #f)))
              #f))
      (let ((sp_1680 (or
                (peg-ds:lit ctx pos "_Alignof" 8 #\_ "'_Alignof'")
                (peg-ds:lit ctx pos "__alignof__" 11 #\_ "'__alignof__'")
                (peg-ds:lit ctx pos "__alignof" 9 #\_ "'__alignof'"))))
          (if sp_1680
              (let ((sv_1681 (parse-ctx-res-val ctx)))
                (let ((sp_1682 (let ((pred_1684 (c99ds-ident_cont ctx env sp_1680)))
                          (if pred_1684
                              #f
                              (begin (parse-ctx-res-val-set! ctx #t) sp_1680)))))
                    (if sp_1682
                        (let ((sv_1683 (parse-ctx-res-val ctx)))
                          (let ((sp_1685 (c99ds-ws ctx env sp_1682)))
                              (if sp_1685
                                  (let ((sv_1686 (parse-ctx-res-val ctx)))
                                    (let ((sp_1687 (c99ds-unary_expr ctx env sp_1685)))
                                        (if sp_1687
                                            (let ((sv_1688 (parse-ctx-res-val ctx)))
                                              (begin
                                                  (parse-ctx-res-val-set! ctx (list sv_1681 sv_1683 sv_1686 sv_1688))
                                                  sp_1687))
                                            #f)))
                                  #f)))
                        #f)))
              #f))
      (let ((sp_1689 (peg-ds:lit ctx pos "__builtin_offsetof" 18 #\_ "'__builtin_offsetof'")))
          (if sp_1689
              (let ((sv_1690 (parse-ctx-res-val ctx)))
                (let ((sp_1691 (let ((pred_1693 (c99ds-ident_cont ctx env sp_1689)))
                          (if pred_1693
                              #f
                              (begin (parse-ctx-res-val-set! ctx #t) sp_1689)))))
                    (if sp_1691
                        (let ((sv_1692 (parse-ctx-res-val ctx)))
                          (let ((sp_1694 (c99ds-ws ctx env sp_1691)))
                              (if sp_1694
                                  (let ((sv_1695 (parse-ctx-res-val ctx)))
                                    (let ((sp_1696 (peg-ds:lit1 ctx sp_1694 #\( "(" "'('")))
                                        (if sp_1696
                                            (let ((sv_1697 (parse-ctx-res-val ctx)))
                                              (let ((sp_1698 (c99ds-ws ctx env sp_1696)))
                                                  (if sp_1698
                                                      (let ((sv_1699 (parse-ctx-res-val ctx)))
                                                        (let ((sp_1700 (c99ds-type_name ctx env sp_1698)))
                                                            (if sp_1700
                                                                (let ((sv_1701 (parse-ctx-res-val ctx)))
                                                                  (let ((sp_1702 (peg-ds:lit1 ctx sp_1700 #\, "," "','")))
                                                                      (if sp_1702
                                                                          (let ((sv_1703 (parse-ctx-res-val ctx)))
                                                                            (let ((sp_1704 (c99ds-ws ctx env sp_1702)))
                                                                                (if sp_1704
                                                                                    (let ((sv_1705 (parse-ctx-res-val ctx)))
                                                                                      (let ((sp_1706 (c99ds-offsetof_member_designator ctx env sp_1704)))
                                                                                          (if sp_1706
                                                                                              (let ((sv_1707 (parse-ctx-res-val ctx)))
                                                                                                (let ((sp_1708 (peg-ds:lit1 ctx sp_1706 #\) ")" "')'")))
                                                                                                    (if sp_1708
                                                                                                        (let ((sv_1709 (parse-ctx-res-val ctx)))
                                                                                                          (let ((sp_1710 (c99ds-ws ctx env sp_1708)))
                                                                                                              (if sp_1710
                                                                                                                  (let ((sv_1711 (parse-ctx-res-val ctx)))
                                                                                                                    (begin
                                                                                                                        (parse-ctx-res-val-set! ctx (list sv_1690 sv_1692 sv_1695 sv_1697 sv_1699 sv_1701 sv_1703 sv_1705 sv_1707 sv_1709 sv_1711))
                                                                                                                        sp_1710))
                                                                                                                  #f)))
                                                                                                        #f)))
                                                                                              #f)))
                                                                                    #f)))
                                                                          #f)))
                                                                #f)))
                                                      #f)))
                                            #f)))
                                  #f)))
                        #f)))
              #f))
      (let ((sp_1712 (peg-ds:lit ctx pos "__extension__" 13 #\_ "'__extension__'")))
          (if sp_1712
              (let ((sv_1713 (parse-ctx-res-val ctx)))
                (let ((sp_1714 (let ((pred_1716 (c99ds-ident_cont ctx env sp_1712)))
                          (if pred_1716
                              #f
                              (begin (parse-ctx-res-val-set! ctx #t) sp_1712)))))
                    (if sp_1714
                        (let ((sv_1715 (parse-ctx-res-val ctx)))
                          (let ((sp_1717 (c99ds-ws ctx env sp_1714)))
                              (if sp_1717
                                  (let ((sv_1718 (parse-ctx-res-val ctx)))
                                    (let ((sp_1719 (c99ds-cast_expr ctx env sp_1717)))
                                        (if sp_1719
                                            (let ((sv_1720 (parse-ctx-res-val ctx)))
                                              (begin
                                                  (parse-ctx-res-val-set! ctx (list sv_1713 sv_1715 sv_1718 sv_1720))
                                                  sp_1719))
                                            #f)))
                                  #f)))
                        #f)))
              #f))
      (c99ds-postfix_expr ctx env pos))))
      (if rdec_1721
          (c99ds-decorate-rule 'unary_expr ctx env pos rdec_1721 (parse-ctx-res-val ctx))
          #f)))))

;;; Rule: offsetof_member_designator [memo]
(define (c99ds-offsetof_member_designator ctx env pos)
  (peg-ds:rule-memo ctx 'offsetof_member_designator pos
    (lambda ()
      (let ((rdec_1732 (let ((sp_1722 (c99ds-identifier ctx env pos)))
      (if sp_1722
          (let ((sv_1723 (parse-ctx-res-val ctx)))
            (let ((sp_1724 (c99ds-ws ctx env sp_1722)))
                (if sp_1724
                    (let ((sv_1725 (parse-ctx-res-val ctx)))
                      (let ((sp_1726 (let rloop_1728 ((rcur_1729 sp_1724) (racc_1730 '()))
                                (let ((rnext_1731 (c99ds-offsetof_designator_suffix ctx env rcur_1729)))
                                  (if (and rnext_1731 (> rnext_1731 rcur_1729))
                                      (rloop_1728 rnext_1731 (cons (parse-ctx-res-val ctx) racc_1730))
                                      (begin (parse-ctx-res-val-set! ctx (reverse racc_1730)) rcur_1729))))))
                          (if sp_1726
                              (let ((sv_1727 (parse-ctx-res-val ctx)))
                                (begin
                                    (parse-ctx-res-val-set! ctx (list sv_1723 sv_1725 sv_1727))
                                    sp_1726))
                              #f)))
                    #f)))
          #f))))
      (if rdec_1732
          (c99ds-decorate-rule 'offsetof_member_designator ctx env pos rdec_1732 (parse-ctx-res-val ctx))
          #f)))))

;;; Rule: offsetof_designator_suffix [bare]
(define (c99ds-offsetof_designator_suffix ctx env pos)
  (let ((rdec_1751 (or
      (let ((sp_1733 (peg-ds:lit1 ctx pos #\. "." "'.'")))
          (if sp_1733
              (let ((sv_1734 (parse-ctx-res-val ctx)))
                (let ((sp_1735 (c99ds-ws ctx env sp_1733)))
                    (if sp_1735
                        (let ((sv_1736 (parse-ctx-res-val ctx)))
                          (let ((sp_1737 (c99ds-identifier ctx env sp_1735)))
                              (if sp_1737
                                  (let ((sv_1738 (parse-ctx-res-val ctx)))
                                    (let ((sp_1739 (c99ds-ws ctx env sp_1737)))
                                        (if sp_1739
                                            (let ((sv_1740 (parse-ctx-res-val ctx)))
                                              (begin
                                                  (parse-ctx-res-val-set! ctx (list sv_1734 sv_1736 sv_1738 sv_1740))
                                                  sp_1739))
                                            #f)))
                                  #f)))
                        #f)))
              #f))
      (let ((sp_1741 (peg-ds:lit1 ctx pos #\[ "[" "'['")))
          (if sp_1741
              (let ((sv_1742 (parse-ctx-res-val ctx)))
                (let ((sp_1743 (c99ds-ws ctx env sp_1741)))
                    (if sp_1743
                        (let ((sv_1744 (parse-ctx-res-val ctx)))
                          (let ((sp_1745 (c99ds-constant_expr ctx env sp_1743)))
                              (if sp_1745
                                  (let ((sv_1746 (parse-ctx-res-val ctx)))
                                    (let ((sp_1747 (peg-ds:lit1 ctx sp_1745 #\] "]" "']'")))
                                        (if sp_1747
                                            (let ((sv_1748 (parse-ctx-res-val ctx)))
                                              (let ((sp_1749 (c99ds-ws ctx env sp_1747)))
                                                  (if sp_1749
                                                      (let ((sv_1750 (parse-ctx-res-val ctx)))
                                                        (begin
                                                            (parse-ctx-res-val-set! ctx (list sv_1742 sv_1744 sv_1746 sv_1748 sv_1750))
                                                            sp_1749))
                                                      #f)))
                                            #f)))
                                  #f)))
                        #f)))
              #f)))))
      (if rdec_1751
          (c99ds-decorate-rule 'offsetof_designator_suffix ctx env pos rdec_1751 (parse-ctx-res-val ctx))
          #f)))

;;; Rule: unary_operator [bare]
(define (c99ds-unary_operator ctx env pos)
  (let ((rdec_1772 (or
      (let ((sp_1752 (peg-ds:lit1 ctx pos #\& "&" "'&'")))
          (if sp_1752
              (let ((sv_1753 (parse-ctx-res-val ctx)))
                (let ((sp_1754 (let ((pred_1756 (peg-ds:lit1 ctx sp_1752 #\& "&" "'&'")))
                          (if pred_1756
                              #f
                              (begin (parse-ctx-res-val-set! ctx #t) sp_1752)))))
                    (if sp_1754
                        (let ((sv_1755 (parse-ctx-res-val ctx)))
                          (begin
                              (parse-ctx-res-val-set! ctx (list sv_1753 sv_1755))
                              sp_1754))
                        #f)))
              #f))
      (peg-ds:lit1 ctx pos #\* "*" "'*'")
      (let ((sp_1757 (peg-ds:lit1 ctx pos #\+ "+" "'+'")))
          (if sp_1757
              (let ((sv_1758 (parse-ctx-res-val ctx)))
                (let ((sp_1759 (let ((pred_1761 (peg-ds:lit1 ctx sp_1757 #\+ "+" "'+'")))
                          (if pred_1761
                              #f
                              (begin (parse-ctx-res-val-set! ctx #t) sp_1757)))))
                    (if sp_1759
                        (let ((sv_1760 (parse-ctx-res-val ctx)))
                          (begin
                              (parse-ctx-res-val-set! ctx (list sv_1758 sv_1760))
                              sp_1759))
                        #f)))
              #f))
      (let ((sp_1762 (peg-ds:lit1 ctx pos #\- "-" "'-'")))
          (if sp_1762
              (let ((sv_1763 (parse-ctx-res-val ctx)))
                (let ((sp_1764 (let ((pred_1766 (peg-ds:lit1 ctx sp_1762 #\- "-" "'-'")))
                          (if pred_1766
                              #f
                              (begin (parse-ctx-res-val-set! ctx #t) sp_1762)))))
                    (if sp_1764
                        (let ((sv_1765 (parse-ctx-res-val ctx)))
                          (begin
                              (parse-ctx-res-val-set! ctx (list sv_1763 sv_1765))
                              sp_1764))
                        #f)))
              #f))
      (peg-ds:lit1 ctx pos #\~ "~" "'~'")
      (let ((sp_1767 (peg-ds:lit1 ctx pos #\! "!" "'!'")))
          (if sp_1767
              (let ((sv_1768 (parse-ctx-res-val ctx)))
                (let ((sp_1769 (let ((pred_1771 (peg-ds:lit1 ctx sp_1767 #\= "=" "'='")))
                          (if pred_1771
                              #f
                              (begin (parse-ctx-res-val-set! ctx #t) sp_1767)))))
                    (if sp_1769
                        (let ((sv_1770 (parse-ctx-res-val ctx)))
                          (begin
                              (parse-ctx-res-val-set! ctx (list sv_1768 sv_1770))
                              sp_1769))
                        #f)))
              #f)))))
      (if rdec_1772
          (c99ds-decorate-rule 'unary_operator ctx env pos rdec_1772 (parse-ctx-res-val ctx))
          #f)))

;;; Rule: postfix_expr [lr]
(define (c99ds-postfix_expr ctx env pos)
  (peg-ds:rule-lr ctx 'postfix_expr pos
    (lambda ()
      (let ((rdec_1854 (or
      (let ((sp_1773 (c99ds-postfix_expr ctx env pos)))
          (if sp_1773
              (let ((sv_1774 (parse-ctx-res-val ctx)))
                (let ((sp_1775 (peg-ds:lit1 ctx sp_1773 #\[ "[" "'['")))
                    (if sp_1775
                        (let ((sv_1776 (parse-ctx-res-val ctx)))
                          (let ((sp_1777 (c99ds-ws ctx env sp_1775)))
                              (if sp_1777
                                  (let ((sv_1778 (parse-ctx-res-val ctx)))
                                    (let ((sp_1779 (c99ds-expr ctx env sp_1777)))
                                        (if sp_1779
                                            (let ((sv_1780 (parse-ctx-res-val ctx)))
                                              (let ((sp_1781 (peg-ds:lit1 ctx sp_1779 #\] "]" "']'")))
                                                  (if sp_1781
                                                      (let ((sv_1782 (parse-ctx-res-val ctx)))
                                                        (let ((sp_1783 (c99ds-ws ctx env sp_1781)))
                                                            (if sp_1783
                                                                (let ((sv_1784 (parse-ctx-res-val ctx)))
                                                                  (begin
                                                                      (parse-ctx-res-val-set! ctx (list sv_1774 sv_1776 sv_1778 sv_1780 sv_1782 sv_1784))
                                                                      sp_1783))
                                                                #f)))
                                                      #f)))
                                            #f)))
                                  #f)))
                        #f)))
              #f))
      (let ((sp_1785 (c99ds-postfix_expr ctx env pos)))
          (if sp_1785
              (let ((sv_1786 (parse-ctx-res-val ctx)))
                (let ((sp_1787 (peg-ds:lit1 ctx sp_1785 #\( "(" "'('")))
                    (if sp_1787
                        (let ((sv_1788 (parse-ctx-res-val ctx)))
                          (let ((sp_1789 (c99ds-ws ctx env sp_1787)))
                              (if sp_1789
                                  (let ((sv_1790 (parse-ctx-res-val ctx)))
                                    (let ((sp_1791 (let ((opt_1793 (c99ds-argument_expr_list ctx env sp_1789)))
                                              (if opt_1793
                                                  opt_1793
                                                  (begin (parse-ctx-res-val-set! ctx #f) sp_1789)))))
                                        (if sp_1791
                                            (let ((sv_1792 (parse-ctx-res-val ctx)))
                                              (let ((sp_1794 (peg-ds:lit1 ctx sp_1791 #\) ")" "')'")))
                                                  (if sp_1794
                                                      (let ((sv_1795 (parse-ctx-res-val ctx)))
                                                        (let ((sp_1796 (c99ds-ws ctx env sp_1794)))
                                                            (if sp_1796
                                                                (let ((sv_1797 (parse-ctx-res-val ctx)))
                                                                  (begin
                                                                      (parse-ctx-res-val-set! ctx (list sv_1786 sv_1788 sv_1790 sv_1792 sv_1795 sv_1797))
                                                                      sp_1796))
                                                                #f)))
                                                      #f)))
                                            #f)))
                                  #f)))
                        #f)))
              #f))
      (let ((sp_1798 (c99ds-postfix_expr ctx env pos)))
          (if sp_1798
              (let ((sv_1799 (parse-ctx-res-val ctx)))
                (let ((sp_1800 (peg-ds:lit1 ctx sp_1798 #\. "." "'.'")))
                    (if sp_1800
                        (let ((sv_1801 (parse-ctx-res-val ctx)))
                          (let ((sp_1802 (c99ds-ws ctx env sp_1800)))
                              (if sp_1802
                                  (let ((sv_1803 (parse-ctx-res-val ctx)))
                                    (let ((sp_1804 (c99ds-identifier ctx env sp_1802)))
                                        (if sp_1804
                                            (let ((sv_1805 (parse-ctx-res-val ctx)))
                                              (let ((sp_1806 (c99ds-ws ctx env sp_1804)))
                                                  (if sp_1806
                                                      (let ((sv_1807 (parse-ctx-res-val ctx)))
                                                        (begin
                                                            (parse-ctx-res-val-set! ctx (list sv_1799 sv_1801 sv_1803 sv_1805 sv_1807))
                                                            sp_1806))
                                                      #f)))
                                            #f)))
                                  #f)))
                        #f)))
              #f))
      (let ((sp_1808 (c99ds-postfix_expr ctx env pos)))
          (if sp_1808
              (let ((sv_1809 (parse-ctx-res-val ctx)))
                (let ((sp_1810 (peg-ds:lit ctx sp_1808 "->" 2 #\- "'->'")))
                    (if sp_1810
                        (let ((sv_1811 (parse-ctx-res-val ctx)))
                          (let ((sp_1812 (c99ds-ws ctx env sp_1810)))
                              (if sp_1812
                                  (let ((sv_1813 (parse-ctx-res-val ctx)))
                                    (let ((sp_1814 (c99ds-identifier ctx env sp_1812)))
                                        (if sp_1814
                                            (let ((sv_1815 (parse-ctx-res-val ctx)))
                                              (let ((sp_1816 (c99ds-ws ctx env sp_1814)))
                                                  (if sp_1816
                                                      (let ((sv_1817 (parse-ctx-res-val ctx)))
                                                        (begin
                                                            (parse-ctx-res-val-set! ctx (list sv_1809 sv_1811 sv_1813 sv_1815 sv_1817))
                                                            sp_1816))
                                                      #f)))
                                            #f)))
                                  #f)))
                        #f)))
              #f))
      (let ((sp_1818 (c99ds-postfix_expr ctx env pos)))
          (if sp_1818
              (let ((sv_1819 (parse-ctx-res-val ctx)))
                (let ((sp_1820 (or
                          (peg-ds:lit ctx sp_1818 "++" 2 #\+ "'++'")
                          (peg-ds:lit ctx sp_1818 "--" 2 #\- "'--'"))))
                    (if sp_1820
                        (let ((sv_1821 (parse-ctx-res-val ctx)))
                          (let ((sp_1822 (c99ds-ws ctx env sp_1820)))
                              (if sp_1822
                                  (let ((sv_1823 (parse-ctx-res-val ctx)))
                                    (begin
                                        (parse-ctx-res-val-set! ctx (list sv_1819 sv_1821 sv_1823))
                                        sp_1822))
                                  #f)))
                        #f)))
              #f))
      (let ((sp_1824 (peg-ds:lit1 ctx pos #\( "(" "'('")))
          (if sp_1824
              (let ((sv_1825 (parse-ctx-res-val ctx)))
                (let ((sp_1826 (c99ds-ws ctx env sp_1824)))
                    (if sp_1826
                        (let ((sv_1827 (parse-ctx-res-val ctx)))
                          (let ((sp_1828 (c99ds-type_name ctx env sp_1826)))
                              (if sp_1828
                                  (let ((sv_1829 (parse-ctx-res-val ctx)))
                                    (let ((sp_1830 (peg-ds:lit1 ctx sp_1828 #\) ")" "')'")))
                                        (if sp_1830
                                            (let ((sv_1831 (parse-ctx-res-val ctx)))
                                              (let ((sp_1832 (c99ds-ws ctx env sp_1830)))
                                                  (if sp_1832
                                                      (let ((sv_1833 (parse-ctx-res-val ctx)))
                                                        (let ((sp_1834 (peg-ds:lit1 ctx sp_1832 #\{ "{" "'{'")))
                                                            (if sp_1834
                                                                (let ((sv_1835 (parse-ctx-res-val ctx)))
                                                                  (let ((sp_1836 (c99ds-ws ctx env sp_1834)))
                                                                      (if sp_1836
                                                                          (let ((sv_1837 (parse-ctx-res-val ctx)))
                                                                            (let ((sp_1838 (let ((opt_1840 (let ((sp_1841 (c99ds-initializer_list ctx env sp_1836)))
                                                                                            (if sp_1841
                                                                                                (let ((sv_1842 (parse-ctx-res-val ctx)))
                                                                                                  (let ((sp_1843 (let ((opt_1845 (let ((sp_1846 (peg-ds:lit1 ctx sp_1841 #\, "," "','")))
                                                                                                                  (if sp_1846
                                                                                                                      (let ((sv_1847 (parse-ctx-res-val ctx)))
                                                                                                                        (let ((sp_1848 (c99ds-ws ctx env sp_1846)))
                                                                                                                            (if sp_1848
                                                                                                                                (let ((sv_1849 (parse-ctx-res-val ctx)))
                                                                                                                                  (begin
                                                                                                                                      (parse-ctx-res-val-set! ctx (list sv_1847 sv_1849))
                                                                                                                                      sp_1848))
                                                                                                                                #f)))
                                                                                                                      #f))))
                                                                                                            (if opt_1845
                                                                                                                opt_1845
                                                                                                                (begin (parse-ctx-res-val-set! ctx #f) sp_1841)))))
                                                                                                      (if sp_1843
                                                                                                          (let ((sv_1844 (parse-ctx-res-val ctx)))
                                                                                                            (begin
                                                                                                                (parse-ctx-res-val-set! ctx (list sv_1842 sv_1844))
                                                                                                                sp_1843))
                                                                                                          #f)))
                                                                                                #f))))
                                                                                      (if opt_1840
                                                                                          opt_1840
                                                                                          (begin (parse-ctx-res-val-set! ctx #f) sp_1836)))))
                                                                                (if sp_1838
                                                                                    (let ((sv_1839 (parse-ctx-res-val ctx)))
                                                                                      (let ((sp_1850 (peg-ds:lit1 ctx sp_1838 #\} "}" "'}'")))
                                                                                          (if sp_1850
                                                                                              (let ((sv_1851 (parse-ctx-res-val ctx)))
                                                                                                (let ((sp_1852 (c99ds-ws ctx env sp_1850)))
                                                                                                    (if sp_1852
                                                                                                        (let ((sv_1853 (parse-ctx-res-val ctx)))
                                                                                                          (begin
                                                                                                              (parse-ctx-res-val-set! ctx (list sv_1825 sv_1827 sv_1829 sv_1831 sv_1833 sv_1835 sv_1837 sv_1839 sv_1851 sv_1853))
                                                                                                              sp_1852))
                                                                                                        #f)))
                                                                                              #f)))
                                                                                    #f)))
                                                                          #f)))
                                                                #f)))
                                                      #f)))
                                            #f)))
                                  #f)))
                        #f)))
              #f))
      (c99ds-primary_expr ctx env pos))))
      (if rdec_1854
          (c99ds-decorate-rule 'postfix_expr ctx env pos rdec_1854 (parse-ctx-res-val ctx))
          #f)))))

;;; Rule: argument_expr_list [memo]
(define (c99ds-argument_expr_list ctx env pos)
  (peg-ds:rule-memo ctx 'argument_expr_list pos
    (lambda ()
      (let ((rdec_1871 (let ((sp_1855 (let ((np_1857 (c99ds-assignment_expr ctx env pos)))
            (if np_1857
                (begin
                  (parse-ctx-res-val-set! ctx (cons 'first (parse-ctx-res-val ctx)))
                  np_1857)
                #f))))
      (if sp_1855
          (let ((sv_1856 (parse-ctx-res-val ctx)))
            (let ((sp_1858 (let ((np_1860 (let rloop_1861 ((rcur_1862 sp_1855) (racc_1863 '()))
                            (let ((rnext_1864 (let ((sp_1865 (peg-ds:lit1 ctx rcur_1862 #\, "," "','")))
                                  (if sp_1865
                                      (let ((sv_1866 (parse-ctx-res-val ctx)))
                                        (let ((sp_1867 (c99ds-ws ctx env sp_1865)))
                                            (if sp_1867
                                                (let ((sv_1868 (parse-ctx-res-val ctx)))
                                                  (let ((sp_1869 (c99ds-assignment_expr ctx env sp_1867)))
                                                      (if sp_1869
                                                          (let ((sv_1870 (parse-ctx-res-val ctx)))
                                                            (begin
                                                                (parse-ctx-res-val-set! ctx (list sv_1866 sv_1868 sv_1870))
                                                                sp_1869))
                                                          #f)))
                                                #f)))
                                      #f))))
                              (if (and rnext_1864 (> rnext_1864 rcur_1862))
                                  (rloop_1861 rnext_1864 (cons (parse-ctx-res-val ctx) racc_1863))
                                  (begin (parse-ctx-res-val-set! ctx (reverse racc_1863)) rcur_1862))))))
                      (if np_1860
                          (begin
                            (parse-ctx-res-val-set! ctx (cons 'rest (parse-ctx-res-val ctx)))
                            np_1860)
                          #f))))
                (if sp_1858
                    (let ((sv_1859 (parse-ctx-res-val ctx)))
                      (begin
                          (parse-ctx-res-val-set! ctx (list sv_1856 sv_1859))
                          sp_1858))
                    #f)))
          #f))))
      (if rdec_1871
          (c99ds-decorate-rule 'argument_expr_list ctx env pos rdec_1871 (parse-ctx-res-val ctx))
          #f)))))

;;; Rule: primary_expr [lr]
(define (c99ds-primary_expr ctx env pos)
  (peg-ds:rule-lr ctx 'primary_expr pos
    (lambda ()
      (let ((rdec_1927 (or
      (let ((sp_1872 (peg-ds:lit ctx pos "__builtin_va_arg" 16 #\_ "'__builtin_va_arg'")))
          (if sp_1872
              (let ((sv_1873 (parse-ctx-res-val ctx)))
                (let ((sp_1874 (let ((pred_1876 (c99ds-ident_cont ctx env sp_1872)))
                          (if pred_1876
                              #f
                              (begin (parse-ctx-res-val-set! ctx #t) sp_1872)))))
                    (if sp_1874
                        (let ((sv_1875 (parse-ctx-res-val ctx)))
                          (let ((sp_1877 (c99ds-ws ctx env sp_1874)))
                              (if sp_1877
                                  (let ((sv_1878 (parse-ctx-res-val ctx)))
                                    (let ((sp_1879 (peg-ds:lit1 ctx sp_1877 #\( "(" "'('")))
                                        (if sp_1879
                                            (let ((sv_1880 (parse-ctx-res-val ctx)))
                                              (let ((sp_1881 (c99ds-ws ctx env sp_1879)))
                                                  (if sp_1881
                                                      (let ((sv_1882 (parse-ctx-res-val ctx)))
                                                        (let ((sp_1883 (c99ds-assignment_expr ctx env sp_1881)))
                                                            (if sp_1883
                                                                (let ((sv_1884 (parse-ctx-res-val ctx)))
                                                                  (let ((sp_1885 (peg-ds:lit1 ctx sp_1883 #\, "," "','")))
                                                                      (if sp_1885
                                                                          (let ((sv_1886 (parse-ctx-res-val ctx)))
                                                                            (let ((sp_1887 (c99ds-ws ctx env sp_1885)))
                                                                                (if sp_1887
                                                                                    (let ((sv_1888 (parse-ctx-res-val ctx)))
                                                                                      (let ((sp_1889 (c99ds-type_name ctx env sp_1887)))
                                                                                          (if sp_1889
                                                                                              (let ((sv_1890 (parse-ctx-res-val ctx)))
                                                                                                (let ((sp_1891 (peg-ds:lit1 ctx sp_1889 #\) ")" "')'")))
                                                                                                    (if sp_1891
                                                                                                        (let ((sv_1892 (parse-ctx-res-val ctx)))
                                                                                                          (let ((sp_1893 (c99ds-ws ctx env sp_1891)))
                                                                                                              (if sp_1893
                                                                                                                  (let ((sv_1894 (parse-ctx-res-val ctx)))
                                                                                                                    (begin
                                                                                                                        (parse-ctx-res-val-set! ctx (list sv_1873 sv_1875 sv_1878 sv_1880 sv_1882 sv_1884 sv_1886 sv_1888 sv_1890 sv_1892 sv_1894))
                                                                                                                        sp_1893))
                                                                                                                  #f)))
                                                                                                        #f)))
                                                                                              #f)))
                                                                                    #f)))
                                                                          #f)))
                                                                #f)))
                                                      #f)))
                                            #f)))
                                  #f)))
                        #f)))
              #f))
      (let ((sp_1895 (c99ds-identifier ctx env pos)))
          (if sp_1895
              (let ((sv_1896 (parse-ctx-res-val ctx)))
                (let ((sp_1897 (c99ds-ws ctx env sp_1895)))
                    (if sp_1897
                        (let ((sv_1898 (parse-ctx-res-val ctx)))
                          (begin
                              (parse-ctx-res-val-set! ctx (list sv_1896 sv_1898))
                              sp_1897))
                        #f)))
              #f))
      (let ((sp_1899 (c99ds-constant ctx env pos)))
          (if sp_1899
              (let ((sv_1900 (parse-ctx-res-val ctx)))
                (let ((sp_1901 (c99ds-ws ctx env sp_1899)))
                    (if sp_1901
                        (let ((sv_1902 (parse-ctx-res-val ctx)))
                          (begin
                              (parse-ctx-res-val-set! ctx (list sv_1900 sv_1902))
                              sp_1901))
                        #f)))
              #f))
      (let ((rp1_1907 (let ((sp_1909 (c99ds-string_literal ctx env pos)))
                (if sp_1909
                    (let ((sv_1910 (parse-ctx-res-val ctx)))
                      (let ((sp_1911 (c99ds-ws ctx env sp_1909)))
                          (if sp_1911
                              (let ((sv_1912 (parse-ctx-res-val ctx)))
                                (begin
                                    (parse-ctx-res-val-set! ctx (list sv_1910 sv_1912))
                                    sp_1911))
                              #f)))
                    #f))))
          (if rp1_1907
              (let ((rv1_1908 (parse-ctx-res-val ctx)))
                (if (<= rp1_1907 pos)
                    (begin (parse-ctx-res-val-set! ctx (list rv1_1908)) rp1_1907)
                    (let rloop_1903 ((rcur_1904 rp1_1907) (racc_1905 (list rv1_1908)))
                      (let ((rnext_1906 (let ((sp_1913 (c99ds-string_literal ctx env rcur_1904)))
                        (if sp_1913
                            (let ((sv_1914 (parse-ctx-res-val ctx)))
                              (let ((sp_1915 (c99ds-ws ctx env sp_1913)))
                                  (if sp_1915
                                      (let ((sv_1916 (parse-ctx-res-val ctx)))
                                        (begin
                                            (parse-ctx-res-val-set! ctx (list sv_1914 sv_1916))
                                            sp_1915))
                                      #f)))
                            #f))))
                        (if (and rnext_1906 (> rnext_1906 rcur_1904))
                            (rloop_1903 rnext_1906 (cons (parse-ctx-res-val ctx) racc_1905))
                            (begin (parse-ctx-res-val-set! ctx (reverse racc_1905)) rcur_1904))))))
              #f))
      (let ((sp_1917 (peg-ds:lit1 ctx pos #\( "(" "'('")))
          (if sp_1917
              (let ((sv_1918 (parse-ctx-res-val ctx)))
                (let ((sp_1919 (c99ds-ws ctx env sp_1917)))
                    (if sp_1919
                        (let ((sv_1920 (parse-ctx-res-val ctx)))
                          (let ((sp_1921 (c99ds-expr ctx env sp_1919)))
                              (if sp_1921
                                  (let ((sv_1922 (parse-ctx-res-val ctx)))
                                    (let ((sp_1923 (peg-ds:lit1 ctx sp_1921 #\) ")" "')'")))
                                        (if sp_1923
                                            (let ((sv_1924 (parse-ctx-res-val ctx)))
                                              (let ((sp_1925 (c99ds-ws ctx env sp_1923)))
                                                  (if sp_1925
                                                      (let ((sv_1926 (parse-ctx-res-val ctx)))
                                                        (begin
                                                            (parse-ctx-res-val-set! ctx (list sv_1918 sv_1920 sv_1922 sv_1924 sv_1926))
                                                            sp_1925))
                                                      #f)))
                                            #f)))
                                  #f)))
                        #f)))
              #f)))))
      (if rdec_1927
          (c99ds-decorate-rule 'primary_expr ctx env pos rdec_1927 (parse-ctx-res-val ctx))
          #f)))))

;;; Rule: identifier [bare]
(define (c99ds-identifier ctx env pos)
  (c99ds-leaf-identifier ctx env pos))

;;; Rule: ident_cont [bare]
(define (c99ds-ident_cont ctx env pos)
  (c99ds-leaf-ident-cont ctx env pos))

;;; Rule: c99_keyword [bare]
(define (c99ds-c99_keyword ctx env pos)
  (c99ds-leaf-keyword ctx env pos))

;;; Rule: constant [bare]
(define (c99ds-constant ctx env pos)
  (c99ds-leaf-constant ctx env pos))

;;; Rule: float_constant [bare]
(define (c99ds-float_constant ctx env pos)
  (or
      (let ((sp_1928 (or
                (peg-ds:lit ctx pos "0x" 2 #\0 "'0x'")
                (peg-ds:lit ctx pos "0X" 2 #\0 "'0X'"))))
          (if sp_1928
              (let ((sv_1929 (parse-ctx-res-val ctx)))
                (let ((sp_1930 (let rloop_1932 ((rcur_1933 sp_1928) (racc_1934 '()))
                          (let ((rnext_1935 (peg-ds:char-class ctx rcur_1933 *c99ds-cc-2* "[0-9a-fA-F]")))
                            (if (and rnext_1935 (> rnext_1935 rcur_1933))
                                (rloop_1932 rnext_1935 (cons (parse-ctx-res-val ctx) racc_1934))
                                (begin (parse-ctx-res-val-set! ctx (reverse racc_1934)) rcur_1933))))))
                    (if sp_1930
                        (let ((sv_1931 (parse-ctx-res-val ctx)))
                          (let ((sp_1936 (peg-ds:lit1 ctx sp_1930 #\. "." "'.'")))
                              (if sp_1936
                                  (let ((sv_1937 (parse-ctx-res-val ctx)))
                                    (let ((sp_1938 (let ((rp1_1944 (peg-ds:char-class ctx sp_1936 *c99ds-cc-2* "[0-9a-fA-F]")))
                                              (if rp1_1944
                                                  (let ((rv1_1945 (parse-ctx-res-val ctx)))
                                                    (if (<= rp1_1944 sp_1936)
                                                        (begin (parse-ctx-res-val-set! ctx (list rv1_1945)) rp1_1944)
                                                        (let rloop_1940 ((rcur_1941 rp1_1944) (racc_1942 (list rv1_1945)))
                                                          (let ((rnext_1943 (peg-ds:char-class ctx rcur_1941 *c99ds-cc-2* "[0-9a-fA-F]")))
                                                            (if (and rnext_1943 (> rnext_1943 rcur_1941))
                                                                (rloop_1940 rnext_1943 (cons (parse-ctx-res-val ctx) racc_1942))
                                                                (begin (parse-ctx-res-val-set! ctx (reverse racc_1942)) rcur_1941))))))
                                                  #f))))
                                        (if sp_1938
                                            (let ((sv_1939 (parse-ctx-res-val ctx)))
                                              (let ((sp_1946 (c99ds-binary_exponent ctx env sp_1938)))
                                                  (if sp_1946
                                                      (let ((sv_1947 (parse-ctx-res-val ctx)))
                                                        (let ((sp_1948 (let ((opt_1950 (c99ds-float_suffix ctx env sp_1946)))
                                                                  (if opt_1950
                                                                      opt_1950
                                                                      (begin (parse-ctx-res-val-set! ctx #f) sp_1946)))))
                                                            (if sp_1948
                                                                (let ((sv_1949 (parse-ctx-res-val ctx)))
                                                                  (let ((sp_1951 (let ((pred_1953 (c99ds-ident_cont ctx env sp_1948)))
                                                                            (if pred_1953
                                                                                #f
                                                                                (begin (parse-ctx-res-val-set! ctx #t) sp_1948)))))
                                                                      (if sp_1951
                                                                          (let ((sv_1952 (parse-ctx-res-val ctx)))
                                                                            (begin
                                                                                (parse-ctx-res-val-set! ctx (list sv_1929 sv_1931 sv_1937 sv_1939 sv_1947 sv_1949 sv_1952))
                                                                                sp_1951))
                                                                          #f)))
                                                                #f)))
                                                      #f)))
                                            #f)))
                                  #f)))
                        #f)))
              #f))
      (let ((sp_1954 (or
                (peg-ds:lit ctx pos "0x" 2 #\0 "'0x'")
                (peg-ds:lit ctx pos "0X" 2 #\0 "'0X'"))))
          (if sp_1954
              (let ((sv_1955 (parse-ctx-res-val ctx)))
                (let ((sp_1956 (let ((rp1_1962 (peg-ds:char-class ctx sp_1954 *c99ds-cc-2* "[0-9a-fA-F]")))
                          (if rp1_1962
                              (let ((rv1_1963 (parse-ctx-res-val ctx)))
                                (if (<= rp1_1962 sp_1954)
                                    (begin (parse-ctx-res-val-set! ctx (list rv1_1963)) rp1_1962)
                                    (let rloop_1958 ((rcur_1959 rp1_1962) (racc_1960 (list rv1_1963)))
                                      (let ((rnext_1961 (peg-ds:char-class ctx rcur_1959 *c99ds-cc-2* "[0-9a-fA-F]")))
                                        (if (and rnext_1961 (> rnext_1961 rcur_1959))
                                            (rloop_1958 rnext_1961 (cons (parse-ctx-res-val ctx) racc_1960))
                                            (begin (parse-ctx-res-val-set! ctx (reverse racc_1960)) rcur_1959))))))
                              #f))))
                    (if sp_1956
                        (let ((sv_1957 (parse-ctx-res-val ctx)))
                          (let ((sp_1964 (let ((opt_1966 (peg-ds:lit1 ctx sp_1956 #\. "." "'.'")))
                                    (if opt_1966
                                        opt_1966
                                        (begin (parse-ctx-res-val-set! ctx #f) sp_1956)))))
                              (if sp_1964
                                  (let ((sv_1965 (parse-ctx-res-val ctx)))
                                    (let ((sp_1967 (c99ds-binary_exponent ctx env sp_1964)))
                                        (if sp_1967
                                            (let ((sv_1968 (parse-ctx-res-val ctx)))
                                              (let ((sp_1969 (let ((opt_1971 (c99ds-float_suffix ctx env sp_1967)))
                                                        (if opt_1971
                                                            opt_1971
                                                            (begin (parse-ctx-res-val-set! ctx #f) sp_1967)))))
                                                  (if sp_1969
                                                      (let ((sv_1970 (parse-ctx-res-val ctx)))
                                                        (let ((sp_1972 (let ((pred_1974 (c99ds-ident_cont ctx env sp_1969)))
                                                                  (if pred_1974
                                                                      #f
                                                                      (begin (parse-ctx-res-val-set! ctx #t) sp_1969)))))
                                                            (if sp_1972
                                                                (let ((sv_1973 (parse-ctx-res-val ctx)))
                                                                  (begin
                                                                      (parse-ctx-res-val-set! ctx (list sv_1955 sv_1957 sv_1965 sv_1968 sv_1970 sv_1973))
                                                                      sp_1972))
                                                                #f)))
                                                      #f)))
                                            #f)))
                                  #f)))
                        #f)))
              #f))
      (let ((sp_1975 (let rloop_1977 ((rcur_1978 pos) (racc_1979 '()))
                (let ((rnext_1980 (peg-ds:char-class ctx rcur_1978 *c99ds-cc-3* "[0-9]")))
                  (if (and rnext_1980 (> rnext_1980 rcur_1978))
                      (rloop_1977 rnext_1980 (cons (parse-ctx-res-val ctx) racc_1979))
                      (begin (parse-ctx-res-val-set! ctx (reverse racc_1979)) rcur_1978))))))
          (if sp_1975
              (let ((sv_1976 (parse-ctx-res-val ctx)))
                (let ((sp_1981 (peg-ds:lit1 ctx sp_1975 #\. "." "'.'")))
                    (if sp_1981
                        (let ((sv_1982 (parse-ctx-res-val ctx)))
                          (let ((sp_1983 (let ((rp1_1989 (peg-ds:char-class ctx sp_1981 *c99ds-cc-3* "[0-9]")))
                                    (if rp1_1989
                                        (let ((rv1_1990 (parse-ctx-res-val ctx)))
                                          (if (<= rp1_1989 sp_1981)
                                              (begin (parse-ctx-res-val-set! ctx (list rv1_1990)) rp1_1989)
                                              (let rloop_1985 ((rcur_1986 rp1_1989) (racc_1987 (list rv1_1990)))
                                                (let ((rnext_1988 (peg-ds:char-class ctx rcur_1986 *c99ds-cc-3* "[0-9]")))
                                                  (if (and rnext_1988 (> rnext_1988 rcur_1986))
                                                      (rloop_1985 rnext_1988 (cons (parse-ctx-res-val ctx) racc_1987))
                                                      (begin (parse-ctx-res-val-set! ctx (reverse racc_1987)) rcur_1986))))))
                                        #f))))
                              (if sp_1983
                                  (let ((sv_1984 (parse-ctx-res-val ctx)))
                                    (let ((sp_1991 (let ((opt_1993 (c99ds-decimal_exponent ctx env sp_1983)))
                                              (if opt_1993
                                                  opt_1993
                                                  (begin (parse-ctx-res-val-set! ctx #f) sp_1983)))))
                                        (if sp_1991
                                            (let ((sv_1992 (parse-ctx-res-val ctx)))
                                              (let ((sp_1994 (let ((opt_1996 (c99ds-float_suffix ctx env sp_1991)))
                                                        (if opt_1996
                                                            opt_1996
                                                            (begin (parse-ctx-res-val-set! ctx #f) sp_1991)))))
                                                  (if sp_1994
                                                      (let ((sv_1995 (parse-ctx-res-val ctx)))
                                                        (let ((sp_1997 (let ((pred_1999 (c99ds-ident_cont ctx env sp_1994)))
                                                                  (if pred_1999
                                                                      #f
                                                                      (begin (parse-ctx-res-val-set! ctx #t) sp_1994)))))
                                                            (if sp_1997
                                                                (let ((sv_1998 (parse-ctx-res-val ctx)))
                                                                  (begin
                                                                      (parse-ctx-res-val-set! ctx (list sv_1976 sv_1982 sv_1984 sv_1992 sv_1995 sv_1998))
                                                                      sp_1997))
                                                                #f)))
                                                      #f)))
                                            #f)))
                                  #f)))
                        #f)))
              #f))
      (let ((sp_2000 (let ((rp1_2006 (peg-ds:char-class ctx pos *c99ds-cc-3* "[0-9]")))
                (if rp1_2006
                    (let ((rv1_2007 (parse-ctx-res-val ctx)))
                      (if (<= rp1_2006 pos)
                          (begin (parse-ctx-res-val-set! ctx (list rv1_2007)) rp1_2006)
                          (let rloop_2002 ((rcur_2003 rp1_2006) (racc_2004 (list rv1_2007)))
                            (let ((rnext_2005 (peg-ds:char-class ctx rcur_2003 *c99ds-cc-3* "[0-9]")))
                              (if (and rnext_2005 (> rnext_2005 rcur_2003))
                                  (rloop_2002 rnext_2005 (cons (parse-ctx-res-val ctx) racc_2004))
                                  (begin (parse-ctx-res-val-set! ctx (reverse racc_2004)) rcur_2003))))))
                    #f))))
          (if sp_2000
              (let ((sv_2001 (parse-ctx-res-val ctx)))
                (let ((sp_2008 (peg-ds:lit1 ctx sp_2000 #\. "." "'.'")))
                    (if sp_2008
                        (let ((sv_2009 (parse-ctx-res-val ctx)))
                          (let ((sp_2010 (let ((opt_2012 (c99ds-decimal_exponent ctx env sp_2008)))
                                    (if opt_2012
                                        opt_2012
                                        (begin (parse-ctx-res-val-set! ctx #f) sp_2008)))))
                              (if sp_2010
                                  (let ((sv_2011 (parse-ctx-res-val ctx)))
                                    (let ((sp_2013 (let ((opt_2015 (c99ds-float_suffix ctx env sp_2010)))
                                              (if opt_2015
                                                  opt_2015
                                                  (begin (parse-ctx-res-val-set! ctx #f) sp_2010)))))
                                        (if sp_2013
                                            (let ((sv_2014 (parse-ctx-res-val ctx)))
                                              (let ((sp_2016 (let ((pred_2018 (c99ds-ident_cont ctx env sp_2013)))
                                                        (if pred_2018
                                                            #f
                                                            (begin (parse-ctx-res-val-set! ctx #t) sp_2013)))))
                                                  (if sp_2016
                                                      (let ((sv_2017 (parse-ctx-res-val ctx)))
                                                        (begin
                                                            (parse-ctx-res-val-set! ctx (list sv_2001 sv_2009 sv_2011 sv_2014 sv_2017))
                                                            sp_2016))
                                                      #f)))
                                            #f)))
                                  #f)))
                        #f)))
              #f))
      (let ((sp_2019 (let ((rp1_2025 (peg-ds:char-class ctx pos *c99ds-cc-3* "[0-9]")))
                (if rp1_2025
                    (let ((rv1_2026 (parse-ctx-res-val ctx)))
                      (if (<= rp1_2025 pos)
                          (begin (parse-ctx-res-val-set! ctx (list rv1_2026)) rp1_2025)
                          (let rloop_2021 ((rcur_2022 rp1_2025) (racc_2023 (list rv1_2026)))
                            (let ((rnext_2024 (peg-ds:char-class ctx rcur_2022 *c99ds-cc-3* "[0-9]")))
                              (if (and rnext_2024 (> rnext_2024 rcur_2022))
                                  (rloop_2021 rnext_2024 (cons (parse-ctx-res-val ctx) racc_2023))
                                  (begin (parse-ctx-res-val-set! ctx (reverse racc_2023)) rcur_2022))))))
                    #f))))
          (if sp_2019
              (let ((sv_2020 (parse-ctx-res-val ctx)))
                (let ((sp_2027 (c99ds-decimal_exponent ctx env sp_2019)))
                    (if sp_2027
                        (let ((sv_2028 (parse-ctx-res-val ctx)))
                          (let ((sp_2029 (let ((opt_2031 (c99ds-float_suffix ctx env sp_2027)))
                                    (if opt_2031
                                        opt_2031
                                        (begin (parse-ctx-res-val-set! ctx #f) sp_2027)))))
                              (if sp_2029
                                  (let ((sv_2030 (parse-ctx-res-val ctx)))
                                    (let ((sp_2032 (let ((pred_2034 (c99ds-ident_cont ctx env sp_2029)))
                                              (if pred_2034
                                                  #f
                                                  (begin (parse-ctx-res-val-set! ctx #t) sp_2029)))))
                                        (if sp_2032
                                            (let ((sv_2033 (parse-ctx-res-val ctx)))
                                              (begin
                                                  (parse-ctx-res-val-set! ctx (list sv_2020 sv_2028 sv_2030 sv_2033))
                                                  sp_2032))
                                            #f)))
                                  #f)))
                        #f)))
              #f))))

;;; Rule: decimal_exponent [bare]
(define (c99ds-decimal_exponent ctx env pos)
  (let ((sp_2035 (or
            (peg-ds:lit1 ctx pos #\e "e" "'e'")
            (peg-ds:lit1 ctx pos #\E "E" "'E'"))))
      (if sp_2035
          (let ((sv_2036 (parse-ctx-res-val ctx)))
            (let ((sp_2037 (let ((opt_2039 (or
                            (peg-ds:lit1 ctx sp_2035 #\+ "+" "'+'")
                            (peg-ds:lit1 ctx sp_2035 #\- "-" "'-'"))))
                      (if opt_2039
                          opt_2039
                          (begin (parse-ctx-res-val-set! ctx #f) sp_2035)))))
                (if sp_2037
                    (let ((sv_2038 (parse-ctx-res-val ctx)))
                      (let ((sp_2040 (let ((rp1_2046 (peg-ds:char-class ctx sp_2037 *c99ds-cc-3* "[0-9]")))
                                (if rp1_2046
                                    (let ((rv1_2047 (parse-ctx-res-val ctx)))
                                      (if (<= rp1_2046 sp_2037)
                                          (begin (parse-ctx-res-val-set! ctx (list rv1_2047)) rp1_2046)
                                          (let rloop_2042 ((rcur_2043 rp1_2046) (racc_2044 (list rv1_2047)))
                                            (let ((rnext_2045 (peg-ds:char-class ctx rcur_2043 *c99ds-cc-3* "[0-9]")))
                                              (if (and rnext_2045 (> rnext_2045 rcur_2043))
                                                  (rloop_2042 rnext_2045 (cons (parse-ctx-res-val ctx) racc_2044))
                                                  (begin (parse-ctx-res-val-set! ctx (reverse racc_2044)) rcur_2043))))))
                                    #f))))
                          (if sp_2040
                              (let ((sv_2041 (parse-ctx-res-val ctx)))
                                (begin
                                    (parse-ctx-res-val-set! ctx (list sv_2036 sv_2038 sv_2041))
                                    sp_2040))
                              #f)))
                    #f)))
          #f)))

;;; Rule: binary_exponent [bare]
(define (c99ds-binary_exponent ctx env pos)
  (let ((sp_2048 (or
            (peg-ds:lit1 ctx pos #\p "p" "'p'")
            (peg-ds:lit1 ctx pos #\P "P" "'P'"))))
      (if sp_2048
          (let ((sv_2049 (parse-ctx-res-val ctx)))
            (let ((sp_2050 (let ((opt_2052 (or
                            (peg-ds:lit1 ctx sp_2048 #\+ "+" "'+'")
                            (peg-ds:lit1 ctx sp_2048 #\- "-" "'-'"))))
                      (if opt_2052
                          opt_2052
                          (begin (parse-ctx-res-val-set! ctx #f) sp_2048)))))
                (if sp_2050
                    (let ((sv_2051 (parse-ctx-res-val ctx)))
                      (let ((sp_2053 (let ((rp1_2059 (peg-ds:char-class ctx sp_2050 *c99ds-cc-3* "[0-9]")))
                                (if rp1_2059
                                    (let ((rv1_2060 (parse-ctx-res-val ctx)))
                                      (if (<= rp1_2059 sp_2050)
                                          (begin (parse-ctx-res-val-set! ctx (list rv1_2060)) rp1_2059)
                                          (let rloop_2055 ((rcur_2056 rp1_2059) (racc_2057 (list rv1_2060)))
                                            (let ((rnext_2058 (peg-ds:char-class ctx rcur_2056 *c99ds-cc-3* "[0-9]")))
                                              (if (and rnext_2058 (> rnext_2058 rcur_2056))
                                                  (rloop_2055 rnext_2058 (cons (parse-ctx-res-val ctx) racc_2057))
                                                  (begin (parse-ctx-res-val-set! ctx (reverse racc_2057)) rcur_2056))))))
                                    #f))))
                          (if sp_2053
                              (let ((sv_2054 (parse-ctx-res-val ctx)))
                                (begin
                                    (parse-ctx-res-val-set! ctx (list sv_2049 sv_2051 sv_2054))
                                    sp_2053))
                              #f)))
                    #f)))
          #f)))

;;; Rule: float_suffix [bare]
(define (c99ds-float_suffix ctx env pos)
  (or
      (peg-ds:lit1 ctx pos #\f "f" "'f'")
      (peg-ds:lit1 ctx pos #\F "F" "'F'")
      (peg-ds:lit1 ctx pos #\l "l" "'l'")
      (peg-ds:lit1 ctx pos #\L "L" "'L'")))

;;; Rule: integer_constant [bare]
(define (c99ds-integer_constant ctx env pos)
  (or
      (let ((sp_2061 (or
                (peg-ds:lit ctx pos "0x" 2 #\0 "'0x'")
                (peg-ds:lit ctx pos "0X" 2 #\0 "'0X'"))))
          (if sp_2061
              (let ((sv_2062 (parse-ctx-res-val ctx)))
                (let ((sp_2063 (let ((rp1_2069 (peg-ds:char-class ctx sp_2061 *c99ds-cc-2* "[0-9a-fA-F]")))
                          (if rp1_2069
                              (let ((rv1_2070 (parse-ctx-res-val ctx)))
                                (if (<= rp1_2069 sp_2061)
                                    (begin (parse-ctx-res-val-set! ctx (list rv1_2070)) rp1_2069)
                                    (let rloop_2065 ((rcur_2066 rp1_2069) (racc_2067 (list rv1_2070)))
                                      (let ((rnext_2068 (peg-ds:char-class ctx rcur_2066 *c99ds-cc-2* "[0-9a-fA-F]")))
                                        (if (and rnext_2068 (> rnext_2068 rcur_2066))
                                            (rloop_2065 rnext_2068 (cons (parse-ctx-res-val ctx) racc_2067))
                                            (begin (parse-ctx-res-val-set! ctx (reverse racc_2067)) rcur_2066))))))
                              #f))))
                    (if sp_2063
                        (let ((sv_2064 (parse-ctx-res-val ctx)))
                          (let ((sp_2071 (let ((opt_2073 (c99ds-integer_suffix ctx env sp_2063)))
                                    (if opt_2073
                                        opt_2073
                                        (begin (parse-ctx-res-val-set! ctx #f) sp_2063)))))
                              (if sp_2071
                                  (let ((sv_2072 (parse-ctx-res-val ctx)))
                                    (let ((sp_2074 (let ((pred_2076 (c99ds-ident_cont ctx env sp_2071)))
                                              (if pred_2076
                                                  #f
                                                  (begin (parse-ctx-res-val-set! ctx #t) sp_2071)))))
                                        (if sp_2074
                                            (let ((sv_2075 (parse-ctx-res-val ctx)))
                                              (begin
                                                  (parse-ctx-res-val-set! ctx (list sv_2062 sv_2064 sv_2072 sv_2075))
                                                  sp_2074))
                                            #f)))
                                  #f)))
                        #f)))
              #f))
      (let ((sp_2077 (peg-ds:lit1 ctx pos #\0 "0" "'0'")))
          (if sp_2077
              (let ((sv_2078 (parse-ctx-res-val ctx)))
                (let ((sp_2079 (let rloop_2081 ((rcur_2082 sp_2077) (racc_2083 '()))
                          (let ((rnext_2084 (peg-ds:char-class ctx rcur_2082 *c99ds-cc-4* "[0-7]")))
                            (if (and rnext_2084 (> rnext_2084 rcur_2082))
                                (rloop_2081 rnext_2084 (cons (parse-ctx-res-val ctx) racc_2083))
                                (begin (parse-ctx-res-val-set! ctx (reverse racc_2083)) rcur_2082))))))
                    (if sp_2079
                        (let ((sv_2080 (parse-ctx-res-val ctx)))
                          (let ((sp_2085 (let ((opt_2087 (c99ds-integer_suffix ctx env sp_2079)))
                                    (if opt_2087
                                        opt_2087
                                        (begin (parse-ctx-res-val-set! ctx #f) sp_2079)))))
                              (if sp_2085
                                  (let ((sv_2086 (parse-ctx-res-val ctx)))
                                    (let ((sp_2088 (let ((pred_2090 (c99ds-ident_cont ctx env sp_2085)))
                                              (if pred_2090
                                                  #f
                                                  (begin (parse-ctx-res-val-set! ctx #t) sp_2085)))))
                                        (if sp_2088
                                            (let ((sv_2089 (parse-ctx-res-val ctx)))
                                              (begin
                                                  (parse-ctx-res-val-set! ctx (list sv_2078 sv_2080 sv_2086 sv_2089))
                                                  sp_2088))
                                            #f)))
                                  #f)))
                        #f)))
              #f))
      (let ((sp_2091 (peg-ds:char-class ctx pos *c99ds-cc-5* "[1-9]")))
          (if sp_2091
              (let ((sv_2092 (parse-ctx-res-val ctx)))
                (let ((sp_2093 (let rloop_2095 ((rcur_2096 sp_2091) (racc_2097 '()))
                          (let ((rnext_2098 (peg-ds:char-class ctx rcur_2096 *c99ds-cc-3* "[0-9]")))
                            (if (and rnext_2098 (> rnext_2098 rcur_2096))
                                (rloop_2095 rnext_2098 (cons (parse-ctx-res-val ctx) racc_2097))
                                (begin (parse-ctx-res-val-set! ctx (reverse racc_2097)) rcur_2096))))))
                    (if sp_2093
                        (let ((sv_2094 (parse-ctx-res-val ctx)))
                          (let ((sp_2099 (let ((opt_2101 (c99ds-integer_suffix ctx env sp_2093)))
                                    (if opt_2101
                                        opt_2101
                                        (begin (parse-ctx-res-val-set! ctx #f) sp_2093)))))
                              (if sp_2099
                                  (let ((sv_2100 (parse-ctx-res-val ctx)))
                                    (let ((sp_2102 (let ((pred_2104 (c99ds-ident_cont ctx env sp_2099)))
                                              (if pred_2104
                                                  #f
                                                  (begin (parse-ctx-res-val-set! ctx #t) sp_2099)))))
                                        (if sp_2102
                                            (let ((sv_2103 (parse-ctx-res-val ctx)))
                                              (begin
                                                  (parse-ctx-res-val-set! ctx (list sv_2092 sv_2094 sv_2100 sv_2103))
                                                  sp_2102))
                                            #f)))
                                  #f)))
                        #f)))
              #f))))

;;; Rule: integer_suffix [bare]
(define (c99ds-integer_suffix ctx env pos)
  (or
      (let ((sp_2105 (or
                (peg-ds:lit1 ctx pos #\u "u" "'u'")
                (peg-ds:lit1 ctx pos #\U "U" "'U'"))))
          (if sp_2105
              (let ((sv_2106 (parse-ctx-res-val ctx)))
                (let ((sp_2107 (let ((opt_2109 (or
                                (peg-ds:lit ctx sp_2105 "ll" 2 #\l "'ll'")
                                (peg-ds:lit ctx sp_2105 "LL" 2 #\L "'LL'")
                                (peg-ds:lit1 ctx sp_2105 #\l "l" "'l'")
                                (peg-ds:lit1 ctx sp_2105 #\L "L" "'L'"))))
                          (if opt_2109
                              opt_2109
                              (begin (parse-ctx-res-val-set! ctx #f) sp_2105)))))
                    (if sp_2107
                        (let ((sv_2108 (parse-ctx-res-val ctx)))
                          (begin
                              (parse-ctx-res-val-set! ctx (list sv_2106 sv_2108))
                              sp_2107))
                        #f)))
              #f))
      (let ((sp_2110 (or
                (peg-ds:lit ctx pos "ll" 2 #\l "'ll'")
                (peg-ds:lit ctx pos "LL" 2 #\L "'LL'")
                (peg-ds:lit1 ctx pos #\l "l" "'l'")
                (peg-ds:lit1 ctx pos #\L "L" "'L'"))))
          (if sp_2110
              (let ((sv_2111 (parse-ctx-res-val ctx)))
                (let ((sp_2112 (let ((opt_2114 (or
                                (peg-ds:lit1 ctx sp_2110 #\u "u" "'u'")
                                (peg-ds:lit1 ctx sp_2110 #\U "U" "'U'"))))
                          (if opt_2114
                              opt_2114
                              (begin (parse-ctx-res-val-set! ctx #f) sp_2110)))))
                    (if sp_2112
                        (let ((sv_2113 (parse-ctx-res-val ctx)))
                          (begin
                              (parse-ctx-res-val-set! ctx (list sv_2111 sv_2113))
                              sp_2112))
                        #f)))
              #f))))

;;; Rule: char_constant [bare]
(define (c99ds-char_constant ctx env pos)
  (let ((sp_2115 (let ((opt_2117 (peg-ds:lit1 ctx pos #\L "L" "'L'")))
            (if opt_2117
                opt_2117
                (begin (parse-ctx-res-val-set! ctx #f) pos)))))
      (if sp_2115
          (let ((sv_2116 (parse-ctx-res-val ctx)))
            (let ((sp_2118 (peg-ds:lit1 ctx sp_2115 #\' "'" "'''")))
                (if sp_2118
                    (let ((sv_2119 (parse-ctx-res-val ctx)))
                      (let ((sp_2120 (let ((rp1_2126 (or
                                      (c99ds-escape_seq ctx env sp_2118)
                                      (peg-ds:char-class ctx sp_2118 *c99ds-cc-6* "[^'\\\\\\r\\n]"))))
                                (if rp1_2126
                                    (let ((rv1_2127 (parse-ctx-res-val ctx)))
                                      (if (<= rp1_2126 sp_2118)
                                          (begin (parse-ctx-res-val-set! ctx (list rv1_2127)) rp1_2126)
                                          (let rloop_2122 ((rcur_2123 rp1_2126) (racc_2124 (list rv1_2127)))
                                            (let ((rnext_2125 (or
                                              (c99ds-escape_seq ctx env rcur_2123)
                                              (peg-ds:char-class ctx rcur_2123 *c99ds-cc-6* "[^'\\\\\\r\\n]"))))
                                              (if (and rnext_2125 (> rnext_2125 rcur_2123))
                                                  (rloop_2122 rnext_2125 (cons (parse-ctx-res-val ctx) racc_2124))
                                                  (begin (parse-ctx-res-val-set! ctx (reverse racc_2124)) rcur_2123))))))
                                    #f))))
                          (if sp_2120
                              (let ((sv_2121 (parse-ctx-res-val ctx)))
                                (let ((sp_2128 (peg-ds:lit1 ctx sp_2120 #\' "'" "'''")))
                                    (if sp_2128
                                        (let ((sv_2129 (parse-ctx-res-val ctx)))
                                          (begin
                                              (parse-ctx-res-val-set! ctx (list sv_2116 sv_2119 sv_2121 sv_2129))
                                              sp_2128))
                                        #f)))
                              #f)))
                    #f)))
          #f)))

;;; Rule: string_literal [bare]
(define (c99ds-string_literal ctx env pos)
  (c99ds-leaf-string-literal ctx env pos))

;;; Rule: escape_seq [bare]
(define (c99ds-escape_seq ctx env pos)
  (let ((sp_2130 (peg-ds:lit1 ctx pos #\\ "\\" "'\\'")))
      (if sp_2130
          (let ((sv_2131 (parse-ctx-res-val ctx)))
            (let ((sp_2132 (peg-ds:any-char ctx sp_2130)))
                (if sp_2132
                    (let ((sv_2133 (parse-ctx-res-val ctx)))
                      (begin
                          (parse-ctx-res-val-set! ctx (list sv_2131 sv_2133))
                          sp_2132))
                    #f)))
          #f)))

;;; Rule: c99_punctuator [bare]
(define (c99ds-c99_punctuator ctx env pos)
  (or
      (peg-ds:lit ctx pos "<<=" 3 #\< "'<<='")
      (peg-ds:lit ctx pos ">>=" 3 #\> "'>>='")
      (peg-ds:lit ctx pos "..." 3 #\. "'...'")
      (peg-ds:lit ctx pos "->" 2 #\- "'->'")
      (peg-ds:lit ctx pos "++" 2 #\+ "'++'")
      (peg-ds:lit ctx pos "--" 2 #\- "'--'")
      (peg-ds:lit ctx pos "<<" 2 #\< "'<<'")
      (peg-ds:lit ctx pos ">>" 2 #\> "'>>'")
      (peg-ds:lit ctx pos "<=" 2 #\< "'<='")
      (peg-ds:lit ctx pos ">=" 2 #\> "'>='")
      (peg-ds:lit ctx pos "==" 2 #\= "'=='")
      (peg-ds:lit ctx pos "!=" 2 #\! "'!='")
      (peg-ds:lit ctx pos "&&" 2 #\& "'&&'")
      (peg-ds:lit ctx pos "||" 2 #\| "'||'")
      (peg-ds:lit ctx pos "+=" 2 #\+ "'+='")
      (peg-ds:lit ctx pos "-=" 2 #\- "'-='")
      (peg-ds:lit ctx pos "*=" 2 #\* "'*='")
      (peg-ds:lit ctx pos "/=" 2 #\/ "'/='")
      (peg-ds:lit ctx pos "%=" 2 #\% "'%='")
      (peg-ds:lit ctx pos "&=" 2 #\& "'&='")
      (peg-ds:lit ctx pos "^=" 2 #\^ "'^='")
      (peg-ds:lit ctx pos "|=" 2 #\| "'|='")
      (peg-ds:lit ctx pos "##" 2 #\# "'##'")
      (peg-ds:lit ctx pos "<:" 2 #\< "'<:'")
      (peg-ds:lit ctx pos ":>" 2 #\: "':>'")
      (peg-ds:lit ctx pos "<%" 2 #\< "'<%'")
      (peg-ds:lit ctx pos "%>" 2 #\% "'%>'")
      (peg-ds:lit ctx pos "%:" 2 #\% "'%:'")
      (peg-ds:lit1 ctx pos #\[ "[" "'['")
      (peg-ds:lit1 ctx pos #\] "]" "']'")
      (peg-ds:lit1 ctx pos #\( "(" "'('")
      (peg-ds:lit1 ctx pos #\) ")" "')'")
      (peg-ds:lit1 ctx pos #\{ "{" "'{'")
      (peg-ds:lit1 ctx pos #\} "}" "'}'")
      (peg-ds:lit1 ctx pos #\. "." "'.'")
      (peg-ds:lit1 ctx pos #\& "&" "'&'")
      (peg-ds:lit1 ctx pos #\* "*" "'*'")
      (peg-ds:lit1 ctx pos #\+ "+" "'+'")
      (peg-ds:lit1 ctx pos #\- "-" "'-'")
      (peg-ds:lit1 ctx pos #\~ "~" "'~'")
      (peg-ds:lit1 ctx pos #\! "!" "'!'")
      (peg-ds:lit1 ctx pos #\/ "/" "'/'")
      (peg-ds:lit1 ctx pos #\% "%" "'%'")
      (peg-ds:lit1 ctx pos #\< "<" "'<'")
      (peg-ds:lit1 ctx pos #\> ">" "'>'")
      (peg-ds:lit1 ctx pos #\^ "^" "'^'")
      (peg-ds:lit1 ctx pos #\| "|" "'|'")
      (peg-ds:lit1 ctx pos #\? "?" "'?'")
      (peg-ds:lit1 ctx pos #\: ":" "':'")
      (peg-ds:lit1 ctx pos #\; ";" "';'")
      (peg-ds:lit1 ctx pos #\= "=" "'='")
      (peg-ds:lit1 ctx pos #\, "," "','")
      (peg-ds:lit1 ctx pos #\# "#" "'#'")))

;;; Rule: c99_raw_token [bare]
(define (c99ds-c99_raw_token ctx env pos)
  (or
      (let ((np_2134 (c99ds-char_constant ctx env pos)))
          (if np_2134
              (begin
                (parse-ctx-res-val-set! ctx (cons 'ch (parse-ctx-res-val ctx)))
                np_2134)
              #f))
      (let ((np_2135 (c99ds-string_literal ctx env pos)))
          (if np_2135
              (begin
                (parse-ctx-res-val-set! ctx (cons 'str (parse-ctx-res-val ctx)))
                np_2135)
              #f))
      (let ((np_2136 (c99ds-c99_keyword ctx env pos)))
          (if np_2136
              (begin
                (parse-ctx-res-val-set! ctx (cons 'kw (parse-ctx-res-val ctx)))
                np_2136)
              #f))
      (let ((np_2137 (c99ds-identifier ctx env pos)))
          (if np_2137
              (begin
                (parse-ctx-res-val-set! ctx (cons 'id (parse-ctx-res-val ctx)))
                np_2137)
              #f))
      (let ((np_2138 (c99ds-float_constant ctx env pos)))
          (if np_2138
              (begin
                (parse-ctx-res-val-set! ctx (cons 'flt (parse-ctx-res-val ctx)))
                np_2138)
              #f))
      (let ((np_2139 (c99ds-integer_constant ctx env pos)))
          (if np_2139
              (begin
                (parse-ctx-res-val-set! ctx (cons 'int (parse-ctx-res-val ctx)))
                np_2139)
              #f))
      (let ((np_2140 (c99ds-c99_punctuator ctx env pos)))
          (if np_2140
              (begin
                (parse-ctx-res-val-set! ctx (cons 'punct (parse-ctx-res-val ctx)))
                np_2140)
              #f))))

;;; Rule: ws [bare]
(define (c99ds-ws ctx env pos)
  (c99ds-leaf-ws ctx env pos))

;;; Rule: line_comment [bare]
(define (c99ds-line_comment ctx env pos)
  (let ((sp_2141 (peg-ds:lit ctx pos "//" 2 #\/ "'//'")))
      (if sp_2141
          (let ((sv_2142 (parse-ctx-res-val ctx)))
            (let ((sp_2143 (let rloop_2145 ((rcur_2146 sp_2141) (racc_2147 '()))
                      (let ((rnext_2148 (peg-ds:char-class ctx rcur_2146 *c99ds-cc-9* "[^\\r\\n]")))
                        (if (and rnext_2148 (> rnext_2148 rcur_2146))
                            (rloop_2145 rnext_2148 (cons (parse-ctx-res-val ctx) racc_2147))
                            (begin (parse-ctx-res-val-set! ctx (reverse racc_2147)) rcur_2146))))))
                (if sp_2143
                    (let ((sv_2144 (parse-ctx-res-val ctx)))
                      (begin
                          (parse-ctx-res-val-set! ctx (list sv_2142 sv_2144))
                          sp_2143))
                    #f)))
          #f)))

;;; Rule: block_comment [bare]
(define (c99ds-block_comment ctx env pos)
  (let ((sp_2149 (peg-ds:lit ctx pos "/*" 2 #\/ "'/*'")))
      (if sp_2149
          (let ((sv_2150 (parse-ctx-res-val ctx)))
            (let ((sp_2151 (let rloop_2153 ((rcur_2154 sp_2149) (racc_2155 '()))
                      (let ((rnext_2156 (let ((sp_2157 (let ((pred_2159 (peg-ds:lit ctx rcur_2154 "*/" 2 #\* "'*/'")))
                                  (if pred_2159
                                      #f
                                      (begin (parse-ctx-res-val-set! ctx #t) rcur_2154)))))
                            (if sp_2157
                                (let ((sv_2158 (parse-ctx-res-val ctx)))
                                  (let ((sp_2160 (peg-ds:any-char ctx sp_2157)))
                                      (if sp_2160
                                          (let ((sv_2161 (parse-ctx-res-val ctx)))
                                            (begin
                                                (parse-ctx-res-val-set! ctx (list sv_2158 sv_2161))
                                                sp_2160))
                                          #f)))
                                #f))))
                        (if (and rnext_2156 (> rnext_2156 rcur_2154))
                            (rloop_2153 rnext_2156 (cons (parse-ctx-res-val ctx) racc_2155))
                            (begin (parse-ctx-res-val-set! ctx (reverse racc_2155)) rcur_2154))))))
                (if sp_2151
                    (let ((sv_2152 (parse-ctx-res-val ctx)))
                      (let ((sp_2162 (peg-ds:lit ctx sp_2151 "*/" 2 #\* "'*/'")))
                          (if sp_2162
                              (let ((sv_2163 (parse-ctx-res-val ctx)))
                                (begin
                                    (parse-ctx-res-val-set! ctx (list sv_2150 sv_2152 sv_2163))
                                    sp_2162))
                              #f)))
                    #f)))
          #f)))

;;; Rule: pp_line [bare]
(define (c99ds-pp_line ctx env pos)
  (let ((sp_2164 (peg-ds:lit1 ctx pos #\# "#" "'#'")))
      (if sp_2164
          (let ((sv_2165 (parse-ctx-res-val ctx)))
            (let ((sp_2166 (let rloop_2168 ((rcur_2169 sp_2164) (racc_2170 '()))
                      (let ((rnext_2171 (peg-ds:char-class ctx rcur_2169 *c99ds-cc-9* "[^\\r\\n]")))
                        (if (and rnext_2171 (> rnext_2171 rcur_2169))
                            (rloop_2168 rnext_2171 (cons (parse-ctx-res-val ctx) racc_2170))
                            (begin (parse-ctx-res-val-set! ctx (reverse racc_2170)) rcur_2169))))))
                (if sp_2166
                    (let ((sv_2167 (parse-ctx-res-val ctx)))
                      (begin
                          (parse-ctx-res-val-set! ctx (list sv_2165 sv_2167))
                          sp_2166))
                    #f)))
          #f)))

;;; Top-Level Direct-Style Parser Entrypoints
(define c99ds-parse-partial
  (case-lambda
    ((env text)
     (peg-ds:parse-partial (lambda (ctx pos) (c99ds-translation_unit ctx env pos)) text))
    ((env text start-pos)
     (peg-ds:parse-partial (lambda (ctx pos) (c99ds-translation_unit ctx env pos)) text start-pos))))

(define (c99ds-parse env text)
  (peg-ds:parse (lambda (ctx pos) (c99ds-translation_unit ctx env pos)) text))
