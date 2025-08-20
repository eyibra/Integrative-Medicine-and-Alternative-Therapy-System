;; Patient Outcomes Tracking Smart Contract
;; Manages secure patient health records, treatment history, and outcome measurement

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u300))
(define-constant ERR-PATIENT-NOT-FOUND (err u301))
(define-constant ERR-PATIENT-EXISTS (err u302))
(define-constant ERR-INVALID-PATIENT-DATA (err u303))
(define-constant ERR-TREATMENT-NOT-FOUND (err u304))
(define-constant ERR-INVALID-OUTCOME (err u305))
(define-constant ERR-CONSENT-REQUIRED (err u306))
(define-constant ERR-INVALID-METRIC (err u307))
(define-constant ERR-ACCESS-DENIED (err u308))

;; Data Variables
(define-data-var next-patient-id uint u1)
(define-data-var next-treatment-record-id uint u1)
(define-data-var next-outcome-id uint u1)

;; Data Maps
(define-map patients
  { patient-id: uint }
  {
    encrypted-personal-info: (string-ascii 500),
    date-of-birth-hash: (buff 32),
    registration-date: uint,
    primary-practitioner: (optional uint),
    emergency-contact-hash: (buff 32),
    medical-history-hash: (buff 32),
    consent-research: bool,
    consent-data-sharing: bool,
    consent-anonymous-analytics: bool,
    last-updated: uint,
    is-active: bool
  }
)

(define-map patient-access-control
  { patient-id: uint, accessor: principal }
  {
    access-level: (string-ascii 20),
    granted-by: principal,
    granted-date: uint,
    expiry-date: (optional uint),
    access-reason: (string-ascii 200)
  }
)

(define-map treatment-records
  { treatment-record-id: uint }
  {
    patient-id: uint,
    practitioner-id: uint,
    protocol-id: (optional uint),
    treatment-type: (string-ascii 100),
    start-date: uint,
    end-date: (optional uint),
    status: (string-ascii 20),
    initial-symptoms: (string-ascii 300),
    treatment-plan: (string-ascii 500),
    notes: (string-ascii 500),
    created-by: principal,
    last-updated: uint
  }
)

(define-map outcome-measurements
  { outcome-id: uint }
  {
    treatment-record-id: uint,
    measurement-date: uint,
    measurement-type: (string-ascii 50),
    baseline-value: (optional uint),
    current-value: uint,
    improvement-percentage: int,
    measurement-unit: (string-ascii 20),
    notes: (string-ascii 200),
    measured-by: principal
  }
)

(define-map standardized-metrics
  { patient-id: uint, metric-type: (string-ascii 50) }
  {
    initial-score: uint,
    current-score: uint,
    target-score: uint,
    measurement-frequency: uint,
    last-measurement: uint,
    trend: (string-ascii 20),
    improvement-rate: int
  }
)

(define-map patient-consent-log
  { patient-id: uint, consent-type: (string-ascii 50) }
  {
    consent-given: bool,
    consent-date: uint,
    consent-expiry: (optional uint),
    witnessed-by: (optional principal),
    revocation-date: (optional uint)
  }
)

(define-map authorized-healthcare-providers
  { provider: principal }
  { is-authorized: bool }
)

;; Authorization Functions
(define-private (is-contract-owner)
  (is-eq tx-sender CONTRACT-OWNER)
)

(define-private (is-authorized-provider)
  (default-to false (get is-authorized (map-get? authorized-healthcare-providers { provider: tx-sender })))
)

(define-private (has-patient-access (patient-id uint) (required-level (string-ascii 20)))
  (match (map-get? patient-access-control { patient-id: patient-id, accessor: tx-sender })
    access-info (and
      (or
        (is-eq (get access-level access-info) "full")
        (is-eq (get access-level access-info) required-level)
      )
      (match (get expiry-date access-info)
        expiry (> expiry block-height)
        true
      )
    )
    false
  )
)

;; Admin Functions
(define-public (add-authorized-provider (provider principal))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (ok (map-set authorized-healthcare-providers { provider: provider } { is-authorized: true }))
  )
)

(define-public (remove-authorized-provider (provider principal))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (ok (map-set authorized-healthcare-providers { provider: provider } { is-authorized: false }))
  )
)

;; Patient Registration
(define-public (register-patient
  (encrypted-personal-info (string-ascii 500))
  (date-of-birth-hash (buff 32))
  (emergency-contact-hash (buff 32))
  (medical-history-hash (buff 32))
  (primary-practitioner (optional uint))
)
  (let
    (
      (patient-id (var-get next-patient-id))
      (current-block-height block-height)
    )
    (asserts! (is-authorized-provider) ERR-NOT-AUTHORIZED)
    (asserts! (> (len encrypted-personal-info) u0) ERR-INVALID-PATIENT-DATA)

    (map-set patients
      { patient-id: patient-id }
      {
        encrypted-personal-info: encrypted-personal-info,
        date-of-birth-hash: date-of-birth-hash,
        registration-date: current-block-height,
        primary-practitioner: primary-practitioner,
        emergency-contact-hash: emergency-contact-hash,
        medical-history-hash: medical-history-hash,
        consent-research: false,
        consent-data-sharing: false,
        consent-anonymous-analytics: false,
        last-updated: current-block-height,
        is-active: true
      }
    )

    ;; Grant full access to registering provider
    (map-set patient-access-control
      { patient-id: patient-id, accessor: tx-sender }
      {
        access-level: "full",
        granted-by: tx-sender,
        granted-date: current-block-height,
        expiry-date: none,
        access-reason: "Primary healthcare provider"
      }
    )

    (var-set next-patient-id (+ patient-id u1))
    (ok patient-id)
  )
)

;; Grant Patient Access
(define-public (grant-patient-access
  (patient-id uint)
  (accessor principal)
  (access-level (string-ascii 20))
  (expiry-date (optional uint))
  (access-reason (string-ascii 200))
)
  (let
    (
      (patient (unwrap! (map-get? patients { patient-id: patient-id }) ERR-PATIENT-NOT-FOUND))
      (current-block-height block-height)
    )
    (asserts! (has-patient-access patient-id "full") ERR-NOT-AUTHORIZED)

    (ok (map-set patient-access-control
      { patient-id: patient-id, accessor: accessor }
      {
        access-level: access-level,
        granted-by: tx-sender,
        granted-date: current-block-height,
        expiry-date: expiry-date,
        access-reason: access-reason
      }
    ))
  )
)

;; Update Patient Consent
(define-public (update-patient-consent
  (patient-id uint)
  (consent-research bool)
  (consent-data-sharing bool)
  (consent-anonymous-analytics bool)
)
  (let
    (
      (patient (unwrap! (map-get? patients { patient-id: patient-id }) ERR-PATIENT-NOT-FOUND))
      (current-block-height block-height)
    )
    (asserts! (has-patient-access patient-id "full") ERR-NOT-AUTHORIZED)

    ;; Log consent changes
    (map-set patient-consent-log
      { patient-id: patient-id, consent-type: "research" }
      {
        consent-given: consent-research,
        consent-date: current-block-height,
        consent-expiry: none,
        witnessed-by: (some tx-sender),
        revocation-date: none
      }
    )

    (ok (map-set patients
      { patient-id: patient-id }
      (merge patient {
        consent-research: consent-research,
        consent-data-sharing: consent-data-sharing,
        consent-anonymous-analytics: consent-anonymous-analytics,
        last-updated: current-block-height
      })
    ))
  )
)

;; Create Treatment Record
(define-public (create-treatment-record
  (patient-id uint)
  (practitioner-id uint)
  (protocol-id (optional uint))
  (treatment-type (string-ascii 100))
  (initial-symptoms (string-ascii 300))
  (treatment-plan (string-ascii 500))
)
  (let
    (
      (patient (unwrap! (map-get? patients { patient-id: patient-id }) ERR-PATIENT-NOT-FOUND))
      (treatment-record-id (var-get next-treatment-record-id))
      (current-block-height block-height)
    )
    (asserts! (has-patient-access patient-id "write") ERR-ACCESS-DENIED)
    (asserts! (> (len treatment-type) u0) ERR-INVALID-PATIENT-DATA)

    (map-set treatment-records
      { treatment-record-id: treatment-record-id }
      {
        patient-id: patient-id,
        practitioner-id: practitioner-id,
        protocol-id: protocol-id,
        treatment-type: treatment-type,
        start-date: current-block-height,
        end-date: none,
        status: "active",
        initial-symptoms: initial-symptoms,
        treatment-plan: treatment-plan,
        notes: "",
        created-by: tx-sender,
        last-updated: current-block-height
      }
    )

    (var-set next-treatment-record-id (+ treatment-record-id u1))
    (ok treatment-record-id)
  )
)

;; Record Outcome Measurement
(define-public (record-outcome-measurement
  (treatment-record-id uint)
  (measurement-type (string-ascii 50))
  (baseline-value (optional uint))
  (current-value uint)
  (measurement-unit (string-ascii 20))
  (notes (string-ascii 200))
)
  (let
    (
      (treatment-record (unwrap! (map-get? treatment-records { treatment-record-id: treatment-record-id }) ERR-TREATMENT-NOT-FOUND))
      (patient-id (get patient-id treatment-record))
      (outcome-id (var-get next-outcome-id))
      (current-block-height block-height)
      (improvement-percentage
        (match baseline-value
          baseline (if (> baseline u0)
            (/ (* (- (to-int current-value) (to-int baseline)) 100) (to-int baseline))
            0)
          0
        )
      )
    )
    (asserts! (has-patient-access patient-id "write") ERR-ACCESS-DENIED)
    (asserts! (> (len measurement-type) u0) ERR-INVALID-OUTCOME)

    (map-set outcome-measurements
      { outcome-id: outcome-id }
      {
        treatment-record-id: treatment-record-id,
        measurement-date: current-block-height,
        measurement-type: measurement-type,
        baseline-value: baseline-value,
        current-value: current-value,
        improvement-percentage: improvement-percentage,
        measurement-unit: measurement-unit,
        notes: notes,
        measured-by: tx-sender
      }
    )

    (var-set next-outcome-id (+ outcome-id u1))
    (ok outcome-id)
  )
)

;; Update Standardized Metrics
(define-public (update-standardized-metric
  (patient-id uint)
  (metric-type (string-ascii 50))
  (current-score uint)
  (target-score uint)
)
  (let
    (
      (patient (unwrap! (map-get? patients { patient-id: patient-id }) ERR-PATIENT-NOT-FOUND))
      (current-block-height block-height)
      (existing-metric (map-get? standardized-metrics { patient-id: patient-id, metric-type: metric-type }))
      (initial-score (match existing-metric metric (get initial-score metric) current-score))
      (improvement-rate (if (> initial-score u0)
        (/ (* (- (to-int current-score) (to-int initial-score)) 100) (to-int initial-score))
        0))
      (trend (if (> improvement-rate 0) "improving" (if (< improvement-rate 0) "declining" "stable")))
    )
    (asserts! (has-patient-access patient-id "write") ERR-ACCESS-DENIED)
    (asserts! (<= current-score u100) ERR-INVALID-METRIC)
    (asserts! (<= target-score u100) ERR-INVALID-METRIC)

    (ok (map-set standardized-metrics
      { patient-id: patient-id, metric-type: metric-type }
      {
        initial-score: initial-score,
        current-score: current-score,
        target-score: target-score,
        measurement-frequency: u7,
        last-measurement: current-block-height,
        trend: trend,
        improvement-rate: improvement-rate
      }
    ))
  )
)

;; Complete Treatment
(define-public (complete-treatment
  (treatment-record-id uint)
  (final-notes (string-ascii 500))
)
  (let
    (
      (treatment-record (unwrap! (map-get? treatment-records { treatment-record-id: treatment-record-id }) ERR-TREATMENT-NOT-FOUND))
      (patient-id (get patient-id treatment-record))
      (current-block-height block-height)
    )
    (asserts! (has-patient-access patient-id "write") ERR-ACCESS-DENIED)
    (asserts! (is-eq (get status treatment-record) "active") ERR-INVALID-OUTCOME)

    (ok (map-set treatment-records
      { treatment-record-id: treatment-record-id }
      (merge treatment-record {
        end-date: (some current-block-height),
        status: "completed",
        notes: final-notes,
        last-updated: current-block-height
      })
    ))
  )
)

;; Read-only Functions
(define-read-only (get-patient (patient-id uint))
  (if (has-patient-access patient-id "read")
    (map-get? patients { patient-id: patient-id })
    none
  )
)

(define-read-only (get-treatment-record (treatment-record-id uint))
  (match (map-get? treatment-records { treatment-record-id: treatment-record-id })
    treatment-record
      (if (has-patient-access (get patient-id treatment-record) "read")
        (some treatment-record)
        none)
    none
  )
)

(define-read-only (get-outcome-measurement (outcome-id uint))
  (match (map-get? outcome-measurements { outcome-id: outcome-id })
    outcome
      (match (map-get? treatment-records { treatment-record-id: (get treatment-record-id outcome) })
        treatment-record
          (if (has-patient-access (get patient-id treatment-record) "read")
            (some outcome)
            none)
        none)
    none
  )
)

(define-read-only (get-standardized-metric (patient-id uint) (metric-type (string-ascii 50)))
  (if (has-patient-access patient-id "read")
    (map-get? standardized-metrics { patient-id: patient-id, metric-type: metric-type })
    none
  )
)

(define-read-only (has-research-consent (patient-id uint))
  (match (map-get? patients { patient-id: patient-id })
    patient (get consent-research patient)
    false
  )
)

(define-read-only (get-patient-access-level (patient-id uint) (accessor principal))
  (map-get? patient-access-control { patient-id: patient-id, accessor: accessor })
)

(define-read-only (get-next-patient-id)
  (var-get next-patient-id)
)
