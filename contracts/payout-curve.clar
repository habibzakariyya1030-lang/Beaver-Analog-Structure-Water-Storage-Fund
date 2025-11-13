;; Payout Curve Contract
;; Determines payment amounts based on verified ecosystem service performance
;; with bonuses for multi-year persistence and downstream benefits

;; Error codes
(define-constant ERR-NOT-AUTHORIZED (err u300))
(define-constant ERR-INSUFFICIENT-FUNDS (err u301))
(define-constant ERR-INVALID-AMOUNT (err u302))
(define-constant ERR-PROJECT-NOT-FOUND (err u303))
(define-constant ERR-ALREADY-CLAIMED (err u304))
(define-constant ERR-INVALID-SCORE (err u305))
(define-constant ERR-TRANSFER-FAILED (err u306))
(define-constant ERR-INVALID-PARAMETERS (err u307))

;; Contract administrator
(define-data-var contract-admin principal tx-sender)

;; Fund balance tracking
(define-data-var total-fund-balance uint u0)
(define-data-var total-paid-out uint u0)

;; Payout curve parameters (basis points, where 10000 = 100%)
(define-data-var base-payout-rate uint u1000) ;; 10% of score as base
(define-data-var persistence-bonus-rate uint u500) ;; 5% bonus per year
(define-data-var downstream-multiplier uint u1200) ;; 1.2x for watershed benefits
(define-data-var max-payout-per-period uint u100000000) ;; 100 STX max per period

;; Project registration
(define-map registered-projects
  { project-id: uint }
  {
    site-id: uint,
    owner: principal,
    start-period: uint,
    active: bool,
    total-earned: uint
  }
)

(define-data-var project-counter uint u0)

;; Payment claims
(define-map payment-claims
  { project-id: uint, period: uint }
  {
    ecosystem-score: uint,
    base-payment: uint,
    persistence-bonus: uint,
    downstream-bonus: uint,
    total-payment: uint,
    claimed-at: uint,
    recipient: principal,
    processed: bool
  }
)

;; Performance history for persistence tracking
(define-map performance-history
  { project-id: uint }
  {
    consecutive-periods: uint,
    average-score: uint,
    last-period: uint,
    qualified-for-bonus: bool
  }
)

;; Downstream benefit tracking
(define-map downstream-benefits
  { watershed-id: uint, period: uint }
  {
    participating-projects: uint,
    cumulative-score: uint,
    multiplier-active: bool
  }
)

;; Fund contribution tracking
(define-map fund-contributors
  { contributor: principal }
  { total-contributed: uint, contribution-count: uint }
)

;; Administrative functions
(define-public (update-payout-parameters
  (base-rate uint)
  (persistence-rate uint)
  (downstream-mult uint)
  (max-payout uint))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-admin)) ERR-NOT-AUTHORIZED)
    (asserts! (and (<= base-rate u10000) (<= persistence-rate u10000)) ERR-INVALID-PARAMETERS)
    (var-set base-payout-rate base-rate)
    (var-set persistence-bonus-rate persistence-rate)
    (var-set downstream-multiplier downstream-mult)
    (var-set max-payout-per-period max-payout)
    (ok true)
  )
)

;; Fund management
(define-public (contribute-to-fund (amount uint))
  (begin
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
    (var-set total-fund-balance (+ (var-get total-fund-balance) amount))
    (match (map-get? fund-contributors { contributor: tx-sender })
      existing
        (map-set fund-contributors
          { contributor: tx-sender }
          {
            total-contributed: (+ (get total-contributed existing) amount),
            contribution-count: (+ (get contribution-count existing) u1)
          }
        )
      (map-set fund-contributors
        { contributor: tx-sender }
        { total-contributed: amount, contribution-count: u1 }
      )
    )
    (ok amount)
  )
)

;; Project registration
(define-public (register-project (site-id uint) (start-period uint))
  (let
    (
      (project-id (+ (var-get project-counter) u1))
    )
    (asserts! (> start-period u0) ERR-INVALID-PARAMETERS)
    (map-set registered-projects
      { project-id: project-id }
      {
        site-id: site-id,
        owner: tx-sender,
        start-period: start-period,
        active: true,
        total-earned: u0
      }
    )
    (map-set performance-history
      { project-id: project-id }
      {
        consecutive-periods: u0,
        average-score: u0,
        last-period: u0,
        qualified-for-bonus: false
      }
    )
    (var-set project-counter project-id)
    (ok project-id)
  )
)

(define-public (deactivate-project (project-id uint))
  (let
    (
      (project (unwrap! (map-get? registered-projects { project-id: project-id }) ERR-PROJECT-NOT-FOUND))
    )
    (asserts! (is-eq tx-sender (get owner project)) ERR-NOT-AUTHORIZED)
    (ok (map-set registered-projects
      { project-id: project-id }
      (merge project { active: false })
    ))
  )
)

;; Payment calculation and distribution
(define-public (calculate-and-claim-payment
  (project-id uint)
  (period uint)
  (ecosystem-score uint)
  (watershed-id uint))
  (let
    (
      (project (unwrap! (map-get? registered-projects { project-id: project-id }) ERR-PROJECT-NOT-FOUND))
      (history (unwrap! (map-get? performance-history { project-id: project-id }) ERR-PROJECT-NOT-FOUND))
      (base-payment (calculate-base-payment ecosystem-score))
      (persistence-bonus (calculate-persistence-bonus project-id history))
      (downstream-bonus (calculate-downstream-bonus base-payment watershed-id period))
      (total-payment (+ (+ base-payment persistence-bonus) downstream-bonus))
      (capped-payment (if (<= total-payment (var-get max-payout-per-period)) 
                          total-payment 
                          (var-get max-payout-per-period)))
    )
    (asserts! (get active project) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq tx-sender (get owner project)) ERR-NOT-AUTHORIZED)
    (asserts! (and (> ecosystem-score u0) (<= ecosystem-score u100)) ERR-INVALID-SCORE)
    (asserts! (is-none (map-get? payment-claims { project-id: project-id, period: period })) ERR-ALREADY-CLAIMED)
    (asserts! (>= (var-get total-fund-balance) capped-payment) ERR-INSUFFICIENT-FUNDS)
    
    ;; Record claim
    (map-set payment-claims
      { project-id: project-id, period: period }
      {
        ecosystem-score: ecosystem-score,
        base-payment: base-payment,
        persistence-bonus: persistence-bonus,
        downstream-bonus: downstream-bonus,
        total-payment: capped-payment,
        claimed-at: stacks-block-height,
        recipient: tx-sender,
        processed: true
      }
    )
    
    ;; Update performance history
    (unwrap-panic (update-performance-history project-id period ecosystem-score history))
    
    ;; Process payment
    (try! (as-contract (stx-transfer? capped-payment tx-sender (get owner project))))
    
    ;; Update balances
    (var-set total-fund-balance (- (var-get total-fund-balance) capped-payment))
    (var-set total-paid-out (+ (var-get total-paid-out) capped-payment))
    
    ;; Update project total
    (map-set registered-projects
      { project-id: project-id }
      (merge project { total-earned: (+ (get total-earned project) capped-payment) })
    )
    
    (ok capped-payment)
  )
)

;; Payment calculation helpers
(define-private (calculate-base-payment (score uint))
  (/ (* score (var-get base-payout-rate)) u100)
)

(define-private (calculate-persistence-bonus 
  (project-id uint) 
  (history {consecutive-periods: uint, average-score: uint, last-period: uint, qualified-for-bonus: bool}))
  (if (get qualified-for-bonus history)
    (/ (* (get consecutive-periods history) (var-get persistence-bonus-rate)) u100)
    u0
  )
)

(define-private (calculate-downstream-bonus (base-payment uint) (watershed-id uint) (period uint))
  (match (map-get? downstream-benefits { watershed-id: watershed-id, period: period })
    watershed-data
      (if (and (get multiplier-active watershed-data) (>= (get participating-projects watershed-data) u3))
        (/ (* base-payment (- (var-get downstream-multiplier) u10000)) u10000)
        u0
      )
    u0
  )
)

(define-private (update-performance-history 
  (project-id uint) 
  (period uint) 
  (score uint)
  (history {consecutive-periods: uint, average-score: uint, last-period: uint, qualified-for-bonus: bool}))
  (let
    (
      (is-consecutive (is-eq period (+ (get last-period history) u1)))
      (new-consecutive (if is-consecutive (+ (get consecutive-periods history) u1) u1))
      (new-avg (/ (+ (* (get average-score history) (get consecutive-periods history)) score) new-consecutive))
      (qualifies (>= new-consecutive u2))
    )
    (begin
      (map-set performance-history
        { project-id: project-id }
        {
          consecutive-periods: new-consecutive,
          average-score: new-avg,
          last-period: period,
          qualified-for-bonus: qualifies
        }
      )
      (ok true)
    )
  )
)

;; Watershed coordination
(define-public (register-watershed-participation
  (watershed-id uint)
  (period uint)
  (project-count uint)
  (total-score uint))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-admin)) ERR-NOT-AUTHORIZED)
    (ok (map-set downstream-benefits
      { watershed-id: watershed-id, period: period }
      {
        participating-projects: project-count,
        cumulative-score: total-score,
        multiplier-active: (>= project-count u3)
      }
    ))
  )
)

;; Read-only functions
(define-read-only (get-fund-balance)
  (var-get total-fund-balance)
)

(define-read-only (get-total-paid-out)
  (var-get total-paid-out)
)

(define-read-only (get-project-info (project-id uint))
  (map-get? registered-projects { project-id: project-id })
)

(define-read-only (get-payment-claim (project-id uint) (period uint))
  (map-get? payment-claims { project-id: project-id, period: period })
)

(define-read-only (get-performance-history (project-id uint))
  (map-get? performance-history { project-id: project-id })
)

(define-read-only (get-payout-parameters)
  {
    base-rate: (var-get base-payout-rate),
    persistence-rate: (var-get persistence-bonus-rate),
    downstream-mult: (var-get downstream-multiplier),
    max-payout: (var-get max-payout-per-period)
  }
)

(define-read-only (get-contributor-stats (contributor principal))
  (map-get? fund-contributors { contributor: contributor })
)

(define-read-only (get-total-projects)
  (var-get project-counter)
)

(define-read-only (get-contract-admin)
  (var-get contract-admin)
)

;; title: payout-curve
;; version:
;; summary:
;; description:

;; traits
;;

;; token definitions
;;

;; constants
;;

;; data vars
;;

;; data maps
;;

;; public functions
;;

;; read only functions
;;

;; private functions
;;

