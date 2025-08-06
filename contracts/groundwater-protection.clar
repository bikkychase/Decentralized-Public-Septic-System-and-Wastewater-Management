;; Groundwater Protection Contract
;; Monitors septic systems to prevent contamination of drinking water wells

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u400))
(define-constant ERR-INVALID-WELL (err u401))
(define-constant ERR-INVALID-MONITOR (err u402))
(define-constant ERR-INVALID-READING (err u403))
(define-constant ERR-CONTAMINATION-DETECTED (err u404))
(define-constant ERR-INVALID-THRESHOLD (err u405))

;; Data Variables
(define-data-var next-well-id uint u1)
(define-data-var next-test-id uint u1)
(define-data-var nitrate-threshold uint u10) ;; mg/L
(define-data-var bacteria-threshold uint u0) ;; CFU/100mL

;; Data Maps
(define-map monitoring-wells
  { well-id: uint }
  {
    owner: principal,
    location: (string-ascii 200),
    depth: uint,
    well-type: (string-ascii 50),
    installation-date: uint,
    last-test: uint,
    contamination-status: (string-ascii 20),
    protection-zone: uint
  }
)

(define-map water-quality-monitors
  { monitor: principal }
  {
    name: (string-ascii 100),
    certification: (string-ascii 50),
    lab-license: (string-ascii 50),
    active: bool
  }
)

(define-map water-tests
  { test-id: uint }
  {
    well-id: uint,
    monitor: principal,
    test-date: uint,
    nitrate-level: uint,
    bacteria-count: uint,
    ph-level: uint,
    dissolved-oxygen: uint,
    turbidity: uint,
    test-type: (string-ascii 50),
    compliant: bool
  }
)

(define-map contamination-incidents
  { well-id: uint, incident-date: uint }
  {
    contamination-type: (string-ascii 50),
    severity: (string-ascii 20),
    source-identified: bool,
    remediation-required: bool,
    remediation-completed: bool,
    affected-wells: (list 20 uint)
  }
)

(define-map protection-orders
  { well-id: uint, order-date: uint }
  {
    order-type: (string-ascii 50),
    restrictions: (string-ascii 300),
    compliance-deadline: uint,
    issuing-authority: principal,
    status: (string-ascii 20)
  }
)

(define-map septic-well-distances
  { septic-property-id: uint, well-id: uint }
  {
    distance-feet: uint,
    risk-level: (string-ascii 20),
    monitoring-frequency: uint
  }
)

;; Public Functions

;; Register a monitoring well
(define-public (register-well
  (location (string-ascii 200))
  (depth uint)
  (well-type (string-ascii 50))
  (protection-zone uint))
  (let ((well-id (var-get next-well-id)))
    (asserts! (> depth u0) ERR-INVALID-WELL)
    (asserts! (> protection-zone u0) ERR-INVALID-WELL)
    (map-set monitoring-wells
      { well-id: well-id }
      {
        owner: tx-sender,
        location: location,
        depth: depth,
        well-type: well-type,
        installation-date: block-height,
        last-test: u0,
        contamination-status: "clean",
        protection-zone: protection-zone
      }
    )
    (var-set next-well-id (+ well-id u1))
    (ok well-id)
  )
)

;; Register a water quality monitor
(define-public (register-monitor
  (name (string-ascii 100))
  (certification (string-ascii 50))
  (lab-license (string-ascii 50)))
  (begin
    (map-set water-quality-monitors
      { monitor: tx-sender }
      {
        name: name,
        certification: certification,
        lab-license: lab-license,
        active: true
      }
    )
    (ok true)
  )
)

;; Submit water test results
(define-public (submit-water-test
  (well-id uint)
  (nitrate-level uint)
  (bacteria-count uint)
  (ph-level uint)
  (dissolved-oxygen uint)
  (turbidity uint)
  (test-type (string-ascii 50)))
  (let ((test-id (var-get next-test-id)))
    (asserts! (is-some (map-get? monitoring-wells { well-id: well-id })) ERR-INVALID-WELL)
    (asserts! (is-some (map-get? water-quality-monitors { monitor: tx-sender })) ERR-INVALID-MONITOR)

    (let ((compliant (and
                      (<= nitrate-level (var-get nitrate-threshold))
                      (<= bacteria-count (var-get bacteria-threshold))
                      (>= ph-level u65)
                      (<= ph-level u85))))
      (map-set water-tests
        { test-id: test-id }
        {
          well-id: well-id,
          monitor: tx-sender,
          test-date: block-height,
          nitrate-level: nitrate-level,
          bacteria-count: bacteria-count,
          ph-level: ph-level,
          dissolved-oxygen: dissolved-oxygen,
          turbidity: turbidity,
          test-type: test-type,
          compliant: compliant
        }
      )

      ;; Update well status
      (let ((well (unwrap! (map-get? monitoring-wells { well-id: well-id }) ERR-INVALID-WELL)))
        (map-set monitoring-wells
          { well-id: well-id }
          (merge well {
            last-test: block-height,
            contamination-status: (if compliant "clean" "contaminated")
          })
        )
      )

      ;; Create contamination incident if not compliant
      (if (not compliant)
        (try! (create-contamination-incident well-id))
        true
      )

      (var-set next-test-id (+ test-id u1))
      (ok test-id)
    )
  )
)

;; Create contamination incident
(define-public (create-contamination-incident (well-id uint))
  (begin
    (asserts! (is-some (map-get? monitoring-wells { well-id: well-id })) ERR-INVALID-WELL)
    (map-set contamination-incidents
      { well-id: well-id, incident-date: block-height }
      {
        contamination-type: "unknown",
        severity: "medium",
        source-identified: false,
        remediation-required: true,
        remediation-completed: false,
        affected-wells: (list well-id)
      }
    )
    (ok true)
  )
)

;; Issue protection order
(define-public (issue-protection-order
  (well-id uint)
  (order-type (string-ascii 50))
  (restrictions (string-ascii 300))
  (compliance-deadline uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (is-some (map-get? monitoring-wells { well-id: well-id })) ERR-INVALID-WELL)
    (asserts! (> compliance-deadline block-height) ERR-INVALID-READING)
    (map-set protection-orders
      { well-id: well-id, order-date: block-height }
      {
        order-type: order-type,
        restrictions: restrictions,
        compliance-deadline: compliance-deadline,
        issuing-authority: tx-sender,
        status: "active"
      }
    )
    (ok true)
  )
)

;; Set septic system distance from well
(define-public (set-septic-well-distance (septic-property-id uint) (well-id uint) (distance-feet uint))
  (begin
    (asserts! (is-some (map-get? monitoring-wells { well-id: well-id })) ERR-INVALID-WELL)
    (let ((risk-level (if (< distance-feet u100) "high"
                         (if (< distance-feet u200) "medium" "low")))
          (monitoring-frequency (if (< distance-feet u100) u30
                                  (if (< distance-feet u200) u90 u180))))
      (map-set septic-well-distances
        { septic-property-id: septic-property-id, well-id: well-id }
        {
          distance-feet: distance-feet,
          risk-level: risk-level,
          monitoring-frequency: monitoring-frequency
        }
      )
      (ok true)
    )
  )
)

;; Update contamination incident
(define-public (update-contamination-incident
  (well-id uint)
  (incident-date uint)
  (contamination-type (string-ascii 50))
  (severity (string-ascii 20))
  (source-identified bool))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (let ((incident (unwrap! (map-get? contamination-incidents { well-id: well-id, incident-date: incident-date }) ERR-INVALID-WELL)))
      (map-set contamination-incidents
        { well-id: well-id, incident-date: incident-date }
        (merge incident {
          contamination-type: contamination-type,
          severity: severity,
          source-identified: source-identified
        })
      )
      (ok true)
    )
  )
)

;; Read-only Functions

(define-read-only (get-well (well-id uint))
  (map-get? monitoring-wells { well-id: well-id })
)

(define-read-only (get-monitor (monitor principal))
  (map-get? water-quality-monitors { monitor: monitor })
)

(define-read-only (get-water-test (test-id uint))
  (map-get? water-tests { test-id: test-id })
)

(define-read-only (get-contamination-incident (well-id uint) (incident-date uint))
  (map-get? contamination-incidents { well-id: well-id, incident-date: incident-date })
)

(define-read-only (get-protection-order (well-id uint) (order-date uint))
  (map-get? protection-orders { well-id: well-id, order-date: order-date })
)

(define-read-only (get-septic-well-distance (septic-property-id uint) (well-id uint))
  (map-get? septic-well-distances { septic-property-id: septic-property-id, well-id: well-id })
)

(define-read-only (get-nitrate-threshold)
  (var-get nitrate-threshold)
)

(define-read-only (get-bacteria-threshold)
  (var-get bacteria-threshold)
)

;; Admin Functions

(define-public (set-nitrate-threshold (new-threshold uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (<= new-threshold u50) ERR-INVALID-THRESHOLD)
    (var-set nitrate-threshold new-threshold)
    (ok true)
  )
)

(define-public (set-bacteria-threshold (new-threshold uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (var-set bacteria-threshold new-threshold)
    (ok true)
  )
)

(define-public (deactivate-monitor (monitor principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (let ((monitor-data (unwrap! (map-get? water-quality-monitors { monitor: monitor }) ERR-INVALID-MONITOR)))
      (map-set water-quality-monitors
        { monitor: monitor }
        (merge monitor-data { active: false })
      )
      (ok true)
    )
  )
)
