;; Production Line Monitoring Smart Contract
;; Tracks production lines, quality metrics, downtime, and maintenance schedules

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u100))
(define-constant ERR_NOT_FOUND (err u101))
(define-constant ERR_INVALID_INPUT (err u102))
(define-constant ERR_ALREADY_EXISTS (err u103))
(define-constant ERR_LINE_INACTIVE (err u104))
(define-constant ERR_INVALID_STATUS (err u105))

;; Data Variables
(define-data-var line-counter uint u0)
(define-data-var batch-counter uint u0)

;; Data Maps
(define-map production-lines
    { line-id: uint }
    {
        name: (string-ascii 50),
        manager: principal,
        status: (string-ascii 20),
        capacity: uint,
        efficiency: uint,
        created-at: uint
    }
)

(define-map production-batches
    { batch-id: uint }
    {
        line-id: uint,
        quantity: uint,
        defects: uint,
        start-time: uint,
        end-time: uint,
        quality-score: uint
    }
)

(define-map downtime-records
    { line-id: uint, incident-id: uint }
    {
        reason: (string-ascii 100),
        start-time: uint,
        end-time: uint,
        resolved: bool
    }
)

(define-map maintenance-schedules
    { line-id: uint }
    {
        last-maintenance: uint,
        next-maintenance: uint,
        maintenance-count: uint
    }
)

(define-map line-metrics
    { line-id: uint }
    {
        total-output: uint,
        total-defects: uint,
        total-downtime: uint,
        incident-count: uint
    }
)

(define-map line-managers
    { manager: principal }
    { line-count: uint }
)

;; Read-only functions
(define-read-only (get-line-info (line-id uint))
    (map-get? production-lines { line-id: line-id })
)

(define-read-only (get-batch-info (batch-id uint))
    (map-get? production-batches { batch-id: batch-id })
)

(define-read-only (get-downtime-record (line-id uint) (incident-id uint))
    (map-get? downtime-records { line-id: line-id, incident-id: incident-id })
)

(define-read-only (get-maintenance-schedule (line-id uint))
    (map-get? maintenance-schedules { line-id: line-id })
)

(define-read-only (get-line-metrics (line-id uint))
    (map-get? line-metrics { line-id: line-id })
)

(define-read-only (get-line-counter)
    (ok (var-get line-counter))
)

(define-read-only (get-batch-counter)
    (ok (var-get batch-counter))
)

(define-read-only (calculate-quality-rate (line-id uint))
    (match (map-get? line-metrics { line-id: line-id })
        metrics
        (let ((total (get total-output metrics))
              (defects (get total-defects metrics)))
            (if (> total u0)
                (ok (/ (* (- total defects) u100) total))
                (ok u0)))
        ERR_NOT_FOUND
    )
)

;; Private functions
(define-private (is-line-manager (line-id uint) (caller principal))
    (match (map-get? production-lines { line-id: line-id })
        line (is-eq (get manager line) caller)
        false
    )
)

;; Public functions
(define-public (create-production-line (name (string-ascii 50)) (capacity uint))
    (let ((new-line-id (+ (var-get line-counter) u1)))
        (asserts! (> capacity u0) ERR_INVALID_INPUT)
        (asserts! (> (len name) u0) ERR_INVALID_INPUT)
        (map-set production-lines
            { line-id: new-line-id }
            {
                name: name,
                manager: tx-sender,
                status: "active",
                capacity: capacity,
                efficiency: u100,
                created-at: block-height
            }
        )
        (map-set line-metrics
            { line-id: new-line-id }
            {
                total-output: u0,
                total-defects: u0,
                total-downtime: u0,
                incident-count: u0
            }
        )
        (map-set maintenance-schedules
            { line-id: new-line-id }
            {
                last-maintenance: block-height,
                next-maintenance: (+ block-height u1000),
                maintenance-count: u0
            }
        )
        (var-set line-counter new-line-id)
        (ok new-line-id)
    )
)

(define-public (record-production-batch (line-id uint) (quantity uint) (defects uint))
    (let ((batch-id (+ (var-get batch-counter) u1))
          (line (unwrap! (map-get? production-lines { line-id: line-id }) ERR_NOT_FOUND))
          (metrics (unwrap! (map-get? line-metrics { line-id: line-id }) ERR_NOT_FOUND)))
        (asserts! (is-line-manager line-id tx-sender) ERR_UNAUTHORIZED)
        (asserts! (is-eq (get status line) "active") ERR_LINE_INACTIVE)
        (asserts! (> quantity u0) ERR_INVALID_INPUT)
        (asserts! (<= defects quantity) ERR_INVALID_INPUT)
        (let ((quality (if (> quantity u0) (/ (* (- quantity defects) u100) quantity) u0)))
            (map-set production-batches
                { batch-id: batch-id }
                {
                    line-id: line-id,
                    quantity: quantity,
                    defects: defects,
                    start-time: block-height,
                    end-time: block-height,
                    quality-score: quality
                }
            )
            (map-set line-metrics
                { line-id: line-id }
                {
                    total-output: (+ (get total-output metrics) quantity),
                    total-defects: (+ (get total-defects metrics) defects),
                    total-downtime: (get total-downtime metrics),
                    incident-count: (get incident-count metrics)
                }
            )
            (var-set batch-counter batch-id)
            (ok batch-id)
        )
    )
)

(define-public (record-downtime (line-id uint) (reason (string-ascii 100)) (duration uint))
    (let ((line (unwrap! (map-get? production-lines { line-id: line-id }) ERR_NOT_FOUND))
          (metrics (unwrap! (map-get? line-metrics { line-id: line-id }) ERR_NOT_FOUND))
          (incident-id (+ (get incident-count metrics) u1)))
        (asserts! (is-line-manager line-id tx-sender) ERR_UNAUTHORIZED)
        (asserts! (> (len reason) u0) ERR_INVALID_INPUT)
        (asserts! (> duration u0) ERR_INVALID_INPUT)
        (map-set downtime-records
            { line-id: line-id, incident-id: incident-id }
            {
                reason: reason,
                start-time: block-height,
                end-time: (+ block-height duration),
                resolved: true
            }
        )
        (map-set line-metrics
            { line-id: line-id }
            {
                total-output: (get total-output metrics),
                total-defects: (get total-defects metrics),
                total-downtime: (+ (get total-downtime metrics) duration),
                incident-count: incident-id
            }
        )
        (ok incident-id)
    )
)

(define-public (schedule-maintenance (line-id uint) (blocks-until uint))
    (let ((line (unwrap! (map-get? production-lines { line-id: line-id }) ERR_NOT_FOUND))
          (schedule (unwrap! (map-get? maintenance-schedules { line-id: line-id }) ERR_NOT_FOUND)))
        (asserts! (is-line-manager line-id tx-sender) ERR_UNAUTHORIZED)
        (asserts! (> blocks-until u0) ERR_INVALID_INPUT)
        (map-set maintenance-schedules
            { line-id: line-id }
            {
                last-maintenance: block-height,
                next-maintenance: (+ block-height blocks-until),
                maintenance-count: (+ (get maintenance-count schedule) u1)
            }
        )
        (ok true)
    )
)

(define-public (update-line-status (line-id uint) (new-status (string-ascii 20)))
    (let ((line (unwrap! (map-get? production-lines { line-id: line-id }) ERR_NOT_FOUND)))
        (asserts! (is-line-manager line-id tx-sender) ERR_UNAUTHORIZED)
        (asserts! (or (is-eq new-status "active") 
                     (is-eq new-status "maintenance") 
                     (is-eq new-status "offline")) ERR_INVALID_STATUS)
        (map-set production-lines
            { line-id: line-id }
            (merge line { status: new-status })
        )
        (ok true)
    )
)

(define-public (update-efficiency (line-id uint) (efficiency uint))
    (let ((line (unwrap! (map-get? production-lines { line-id: line-id }) ERR_NOT_FOUND)))
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
        (asserts! (<= efficiency u100) ERR_INVALID_INPUT)
        (map-set production-lines
            { line-id: line-id }
            (merge line { efficiency: efficiency })
        )
        (ok true)
    )
)

(define-public (transfer-management (line-id uint) (new-manager principal))
    (let ((line (unwrap! (map-get? production-lines { line-id: line-id }) ERR_NOT_FOUND)))
        (asserts! (is-line-manager line-id tx-sender) ERR_UNAUTHORIZED)
        (map-set production-lines
            { line-id: line-id }
            (merge line { manager: new-manager })
        )
        (ok true)
    )
)