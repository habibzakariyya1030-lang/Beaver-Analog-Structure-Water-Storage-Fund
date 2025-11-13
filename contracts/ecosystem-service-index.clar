;; Ecosystem Service Index Contract
;; Calculates multi-dimensional ecosystem service scores including
;; flow attenuation, habitat quality, and temperature co-benefits

;; Error codes
(define-constant ERR-NOT-AUTHORIZED (err u200))
(define-constant ERR-INVALID-SCORE (err u201))
(define-constant ERR-SITE-NOT-FOUND (err u202))
(define-constant ERR-INVALID-WEIGHT (err u203))
(define-constant ERR-NO-DATA (err u204))
(define-constant ERR-CALCULATION-ERROR (err u205))
(define-constant ERR-INVALID-PERIOD (err u206))

;; Contract administrator
(define-data-var contract-admin principal tx-sender)

;; Weighting factors for composite score (out of 100)
(define-data-var flow-attenuation-weight uint u40)
(define-data-var habitat-quality-weight uint u35)
(define-data-var temperature-benefit-weight uint u25)

;; Flow attenuation metrics
(define-map flow-attenuation-scores
  { site-id: uint, period: uint }
  {
    peak-reduction-percent: uint,
    volume-stored: uint,
    flood-mitigation-score: uint,
    recorded-by: principal,
    timestamp: uint
  }
)

;; Habitat quality metrics
(define-map habitat-scores
  { site-id: uint, period: uint }
  {
    biodiversity-index: uint,
    wetland-area: uint,
    species-count: uint,
    connectivity-score: uint,
    recorded-by: principal,
    timestamp: uint
  }
)

;; Temperature co-benefits
(define-map temperature-scores
  { site-id: uint, period: uint }
  {
    cooling-effect: uint,
    thermal-refuge-area: uint,
    temperature-stability: uint,
    recorded-by: principal,
    timestamp: uint
  }
)

;; Composite ecosystem service index
(define-map composite-index
  { site-id: uint, period: uint }
  {
    total-score: uint,
    flow-component: uint,
    habitat-component: uint,
    temperature-component: uint,
    calculated-at: uint,
    valid: bool
  }
)

;; Historical trends
(define-map site-trends
  { site-id: uint }
  {
    trend-direction: (string-ascii 20),
    improvement-rate: int,
    baseline-score: uint,
    current-score: uint,
    periods-tracked: uint
  }
)

;; Authorized assessors
(define-map authorized-assessors principal bool)

;; Administrative functions
(define-public (authorize-assessor (assessor principal))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-admin)) ERR-NOT-AUTHORIZED)
    (ok (map-set authorized-assessors assessor true))
  )
)

(define-public (revoke-assessor (assessor principal))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-admin)) ERR-NOT-AUTHORIZED)
    (ok (map-delete authorized-assessors assessor))
  )
)

(define-public (update-weights
  (flow-weight uint)
  (habitat-weight uint)
  (temp-weight uint))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-admin)) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (+ (+ flow-weight habitat-weight) temp-weight) u100) ERR-INVALID-WEIGHT)
    (var-set flow-attenuation-weight flow-weight)
    (var-set habitat-quality-weight habitat-weight)
    (var-set temperature-benefit-weight temp-weight)
    (ok true)
  )
)

;; Score submission functions
(define-public (submit-flow-attenuation-score
  (site-id uint)
  (period uint)
  (peak-reduction-percent uint)
  (volume-stored uint)
  (flood-mitigation-score uint))
  (begin
    (asserts! (is-assessor tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (> period u0) ERR-INVALID-PERIOD)
    (asserts! (and (<= peak-reduction-percent u100) (<= flood-mitigation-score u100)) ERR-INVALID-SCORE)
    (ok (map-set flow-attenuation-scores
      { site-id: site-id, period: period }
      {
        peak-reduction-percent: peak-reduction-percent,
        volume-stored: volume-stored,
        flood-mitigation-score: flood-mitigation-score,
        recorded-by: tx-sender,
        timestamp: stacks-block-height
      }
    ))
  )
)

(define-public (submit-habitat-score
  (site-id uint)
  (period uint)
  (biodiversity-index uint)
  (wetland-area uint)
  (species-count uint)
  (connectivity-score uint))
  (begin
    (asserts! (is-assessor tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (> period u0) ERR-INVALID-PERIOD)
    (asserts! (and (<= biodiversity-index u100) (<= connectivity-score u100)) ERR-INVALID-SCORE)
    (ok (map-set habitat-scores
      { site-id: site-id, period: period }
      {
        biodiversity-index: biodiversity-index,
        wetland-area: wetland-area,
        species-count: species-count,
        connectivity-score: connectivity-score,
        recorded-by: tx-sender,
        timestamp: stacks-block-height
      }
    ))
  )
)

(define-public (submit-temperature-score
  (site-id uint)
  (period uint)
  (cooling-effect uint)
  (thermal-refuge-area uint)
  (temperature-stability uint))
  (begin
    (asserts! (is-assessor tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (> period u0) ERR-INVALID-PERIOD)
    (asserts! (and (<= cooling-effect u100) (<= temperature-stability u100)) ERR-INVALID-SCORE)
    (ok (map-set temperature-scores
      { site-id: site-id, period: period }
      {
        cooling-effect: cooling-effect,
        thermal-refuge-area: thermal-refuge-area,
        temperature-stability: temperature-stability,
        recorded-by: tx-sender,
        timestamp: stacks-block-height
      }
    ))
  )
)

;; Composite score calculation
(define-public (calculate-composite-index (site-id uint) (period uint))
  (let
    (
      (flow-data (unwrap! (map-get? flow-attenuation-scores { site-id: site-id, period: period }) ERR-NO-DATA))
      (habitat-data (unwrap! (map-get? habitat-scores { site-id: site-id, period: period }) ERR-NO-DATA))
      (temp-data (unwrap! (map-get? temperature-scores { site-id: site-id, period: period }) ERR-NO-DATA))
      (flow-component (calculate-flow-component flow-data))
      (habitat-component (calculate-habitat-component habitat-data))
      (temp-component (calculate-temp-component temp-data))
      (total-score (+ (+ flow-component habitat-component) temp-component))
    )
    (map-set composite-index
      { site-id: site-id, period: period }
      {
        total-score: total-score,
        flow-component: flow-component,
        habitat-component: habitat-component,
        temperature-component: temp-component,
        calculated-at: stacks-block-height,
        valid: true
      }
    )
    (unwrap-panic (update-site-trend site-id total-score period))
    (ok total-score)
  )
)

;; Component calculation helpers
(define-private (calculate-flow-component (data {peak-reduction-percent: uint, volume-stored: uint, flood-mitigation-score: uint, recorded-by: principal, timestamp: uint}))
  (let
    (
      (avg-score (/ (+ (get peak-reduction-percent data) (get flood-mitigation-score data)) u2))
      (weighted-score (/ (* avg-score (var-get flow-attenuation-weight)) u100))
    )
    weighted-score
  )
)

(define-private (calculate-habitat-component (data {biodiversity-index: uint, wetland-area: uint, species-count: uint, connectivity-score: uint, recorded-by: principal, timestamp: uint}))
  (let
    (
      (avg-score (/ (+ (get biodiversity-index data) (get connectivity-score data)) u2))
      (weighted-score (/ (* avg-score (var-get habitat-quality-weight)) u100))
    )
    weighted-score
  )
)

(define-private (calculate-temp-component (data {cooling-effect: uint, thermal-refuge-area: uint, temperature-stability: uint, recorded-by: principal, timestamp: uint}))
  (let
    (
      (avg-score (/ (+ (get cooling-effect data) (get temperature-stability data)) u2))
      (weighted-score (/ (* avg-score (var-get temperature-benefit-weight)) u100))
    )
    weighted-score
  )
)

;; Trend analysis
(define-private (update-site-trend (site-id uint) (new-score uint) (period uint))
  (begin
    (match (map-get? site-trends { site-id: site-id })
      existing-trend
        (let
          (
            (score-change (- (to-int new-score) (to-int (get current-score existing-trend))))
            (new-periods (+ (get periods-tracked existing-trend) u1))
            (trend-dir (if (> score-change 0) "improving" (if (< score-change 0) "declining" "stable")))
          )
          (map-set site-trends
            { site-id: site-id }
            {
              trend-direction: trend-dir,
              improvement-rate: score-change,
              baseline-score: (get baseline-score existing-trend),
              current-score: new-score,
              periods-tracked: new-periods
            }
          )
        )
      ;; First trend entry
      (map-set site-trends
        { site-id: site-id }
        {
          trend-direction: "baseline",
          improvement-rate: 0,
          baseline-score: new-score,
          current-score: new-score,
          periods-tracked: u1
        }
      )
    )
    (ok true)
  )
)

;; Read-only functions
(define-read-only (is-assessor (account principal))
  (default-to false (map-get? authorized-assessors account))
)

(define-read-only (get-flow-score (site-id uint) (period uint))
  (map-get? flow-attenuation-scores { site-id: site-id, period: period })
)

(define-read-only (get-habitat-score (site-id uint) (period uint))
  (map-get? habitat-scores { site-id: site-id, period: period })
)

(define-read-only (get-temperature-score (site-id uint) (period uint))
  (map-get? temperature-scores { site-id: site-id, period: period })
)

(define-read-only (get-composite-score (site-id uint) (period uint))
  (map-get? composite-index { site-id: site-id, period: period })
)

(define-read-only (get-site-trend (site-id uint))
  (map-get? site-trends { site-id: site-id })
)

(define-read-only (get-current-weights)
  {
    flow: (var-get flow-attenuation-weight),
    habitat: (var-get habitat-quality-weight),
    temperature: (var-get temperature-benefit-weight)
  }
)

(define-read-only (get-contract-admin)
  (var-get contract-admin)
)

;; Initialize contract
(begin
  (map-set authorized-assessors tx-sender true)
)

;; title: ecosystem-service-index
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

