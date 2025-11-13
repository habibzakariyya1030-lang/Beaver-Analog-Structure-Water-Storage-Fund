;; Hydrologic Oracle Contract
;; Manages submission and validation of hydrological monitoring data
;; for beaver analog structures including baseflow persistence, stage data, and sediment cores

;; Error codes
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-ALREADY-REGISTERED (err u101))
(define-constant ERR-NOT-REGISTERED (err u102))
(define-constant ERR-INVALID-DATA (err u103))
(define-constant ERR-DUPLICATE-ENTRY (err u104))
(define-constant ERR-SITE-NOT-FOUND (err u105))
(define-constant ERR-FUTURE-TIMESTAMP (err u106))
(define-constant ERR-INVALID-MEASUREMENT (err u107))

;; Contract owner
(define-data-var contract-owner principal tx-sender)

;; Oracle registration
(define-map authorized-oracles principal bool)

;; Monitoring sites
(define-map monitoring-sites
  { site-id: uint }
  {
    site-name: (string-ascii 100),
    latitude: int,
    longitude: int,
    owner: principal,
    installation-date: uint,
    active: bool
  }
)

(define-data-var site-counter uint u0)

;; Baseflow persistence data
(define-map baseflow-records
  { site-id: uint, timestamp: uint }
  {
    flow-rate: uint,
    groundwater-level: uint,
    persistence-days: uint,
    oracle: principal,
    recorded-at: uint
  }
)

;; Stage (water level) data
(define-map stage-records
  { site-id: uint, timestamp: uint }
  {
    stage-height: uint,
    peak-stage: uint,
    average-stage: uint,
    oracle: principal,
    recorded-at: uint
  }
)

;; Sediment core data
(define-map sediment-records
  { site-id: uint, sample-id: uint }
  {
    core-depth: uint,
    sediment-volume: uint,
    organic-content: uint,
    collection-date: uint,
    oracle: principal,
    verified: bool
  }
)

(define-data-var sediment-sample-counter uint u0)

;; Data quality flags
(define-map data-quality-flags
  { site-id: uint, timestamp: uint }
  {
    quality-score: uint,
    flagged: bool,
    notes: (string-ascii 200)
  }
)

;; Administrative functions
(define-public (register-oracle (oracle principal))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-owner)) ERR-NOT-AUTHORIZED)
    (asserts! (is-none (map-get? authorized-oracles oracle)) ERR-ALREADY-REGISTERED)
    (ok (map-set authorized-oracles oracle true))
  )
)

(define-public (revoke-oracle (oracle principal))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-owner)) ERR-NOT-AUTHORIZED)
    (ok (map-delete authorized-oracles oracle))
  )
)

(define-public (register-monitoring-site 
  (site-name (string-ascii 100))
  (latitude int)
  (longitude int)
  (installation-date uint))
  (let
    (
      (new-site-id (+ (var-get site-counter) u1))
    )
    (asserts! (> installation-date u0) ERR-INVALID-DATA)
    (map-set monitoring-sites
      { site-id: new-site-id }
      {
        site-name: site-name,
        latitude: latitude,
        longitude: longitude,
        owner: tx-sender,
        installation-date: installation-date,
        active: true
      }
    )
    (var-set site-counter new-site-id)
    (ok new-site-id)
  )
)

(define-public (deactivate-site (site-id uint))
  (let
    (
      (site (unwrap! (map-get? monitoring-sites { site-id: site-id }) ERR-SITE-NOT-FOUND))
    )
    (asserts! (is-eq tx-sender (get owner site)) ERR-NOT-AUTHORIZED)
    (ok (map-set monitoring-sites
      { site-id: site-id }
      (merge site { active: false })
    ))
  )
)

;; Data submission functions
(define-public (submit-baseflow-data
  (site-id uint)
  (timestamp uint)
  (flow-rate uint)
  (groundwater-level uint)
  (persistence-days uint))
  (begin
    (asserts! (is-oracle tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (is-site-active site-id) ERR-SITE-NOT-FOUND)
    (asserts! (<= timestamp stacks-block-height) ERR-FUTURE-TIMESTAMP)
    (asserts! (> flow-rate u0) ERR-INVALID-MEASUREMENT)
    (asserts! (is-none (map-get? baseflow-records { site-id: site-id, timestamp: timestamp })) ERR-DUPLICATE-ENTRY)
    (ok (map-set baseflow-records
      { site-id: site-id, timestamp: timestamp }
      {
        flow-rate: flow-rate,
        groundwater-level: groundwater-level,
        persistence-days: persistence-days,
        oracle: tx-sender,
        recorded-at: stacks-block-height
      }
    ))
  )
)

(define-public (submit-stage-data
  (site-id uint)
  (timestamp uint)
  (stage-height uint)
  (peak-stage uint)
  (average-stage uint))
  (begin
    (asserts! (is-oracle tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (is-site-active site-id) ERR-SITE-NOT-FOUND)
    (asserts! (<= timestamp stacks-block-height) ERR-FUTURE-TIMESTAMP)
    (asserts! (>= peak-stage average-stage) ERR-INVALID-MEASUREMENT)
    (asserts! (is-none (map-get? stage-records { site-id: site-id, timestamp: timestamp })) ERR-DUPLICATE-ENTRY)
    (ok (map-set stage-records
      { site-id: site-id, timestamp: timestamp }
      {
        stage-height: stage-height,
        peak-stage: peak-stage,
        average-stage: average-stage,
        oracle: tx-sender,
        recorded-at: stacks-block-height
      }
    ))
  )
)

(define-public (submit-sediment-data
  (site-id uint)
  (core-depth uint)
  (sediment-volume uint)
  (organic-content uint)
  (collection-date uint))
  (let
    (
      (sample-id (+ (var-get sediment-sample-counter) u1))
    )
    (asserts! (is-oracle tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (is-site-active site-id) ERR-SITE-NOT-FOUND)
    (asserts! (<= collection-date stacks-block-height) ERR-FUTURE-TIMESTAMP)
    (asserts! (and (> core-depth u0) (> sediment-volume u0)) ERR-INVALID-MEASUREMENT)
    (map-set sediment-records
      { site-id: site-id, sample-id: sample-id }
      {
        core-depth: core-depth,
        sediment-volume: sediment-volume,
        organic-content: organic-content,
        collection-date: collection-date,
        oracle: tx-sender,
        verified: false
      }
    )
    (var-set sediment-sample-counter sample-id)
    (ok sample-id)
  )
)

(define-public (verify-sediment-sample (site-id uint) (sample-id uint))
  (let
    (
      (sample (unwrap! (map-get? sediment-records { site-id: site-id, sample-id: sample-id }) ERR-INVALID-DATA))
    )
    (asserts! (is-eq tx-sender (var-get contract-owner)) ERR-NOT-AUTHORIZED)
    (ok (map-set sediment-records
      { site-id: site-id, sample-id: sample-id }
      (merge sample { verified: true })
    ))
  )
)

(define-public (flag-data-quality
  (site-id uint)
  (timestamp uint)
  (quality-score uint)
  (flagged bool)
  (notes (string-ascii 200)))
  (begin
    (asserts! (is-oracle tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (<= quality-score u100) ERR-INVALID-DATA)
    (ok (map-set data-quality-flags
      { site-id: site-id, timestamp: timestamp }
      {
        quality-score: quality-score,
        flagged: flagged,
        notes: notes
      }
    ))
  )
)

;; Read-only functions
(define-read-only (is-oracle (account principal))
  (default-to false (map-get? authorized-oracles account))
)

(define-read-only (is-site-active (site-id uint))
  (match (map-get? monitoring-sites { site-id: site-id })
    site (get active site)
    false
  )
)

(define-read-only (get-site-info (site-id uint))
  (map-get? monitoring-sites { site-id: site-id })
)

(define-read-only (get-baseflow-data (site-id uint) (timestamp uint))
  (map-get? baseflow-records { site-id: site-id, timestamp: timestamp })
)

(define-read-only (get-stage-data (site-id uint) (timestamp uint))
  (map-get? stage-records { site-id: site-id, timestamp: timestamp })
)

(define-read-only (get-sediment-data (site-id uint) (sample-id uint))
  (map-get? sediment-records { site-id: site-id, sample-id: sample-id })
)

(define-read-only (get-data-quality (site-id uint) (timestamp uint))
  (map-get? data-quality-flags { site-id: site-id, timestamp: timestamp })
)

(define-read-only (get-total-sites)
  (var-get site-counter)
)

(define-read-only (get-total-sediment-samples)
  (var-get sediment-sample-counter)
)

(define-read-only (get-contract-owner)
  (var-get contract-owner)
)

;; Initialize contract
(begin
  (map-set authorized-oracles tx-sender true)
)

;; title: hydrologic-oracle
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

