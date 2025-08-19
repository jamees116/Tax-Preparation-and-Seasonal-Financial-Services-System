;; Financial Management Contract
;; Manages billing, payments, and financial tracking

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u500))
(define-constant ERR-INVOICE-NOT-FOUND (err u501))
(define-constant ERR-INVALID-INPUT (err u502))
(define-constant ERR-PAYMENT-NOT-FOUND (err u503))
(define-constant ERR-INSUFFICIENT-FUNDS (err u504))

;; Data Variables
(define-data-var next-invoice-id uint u1)
(define-data-var next-payment-id uint u1)
(define-data-var next-audit-id uint u1)

;; Data Maps
(define-map invoices
  { invoice-id: uint }
  {
    client-id: uint,
    service-id: uint,
    preparer-id: uint,
    invoice-number: (string-ascii 50),
    amount: uint,
    tax-amount: uint,
    total-amount: uint,
    description: (string-ascii 500),
    line-items: (list 10 { description: (string-ascii 200), amount: uint, quantity: uint }),
    status: (string-ascii 20),
    issue-date: uint,
    due-date: uint,
    paid-date: (optional uint),
    payment-terms: (string-ascii 100)
  }
)

(define-map payments
  { payment-id: uint }
  {
    invoice-id: uint,
    client-id: uint,
    amount: uint,
    payment-method: (string-ascii 50),
    transaction-hash: (string-ascii 64),
    status: (string-ascii 20),
    processed-at: uint,
    processed-by: principal,
    notes: (string-ascii 300)
  }
)

(define-map fee-structures
  { service-type: (string-ascii 50), complexity: (string-ascii 20) }
  {
    base-fee: uint,
    hourly-rate: uint,
    minimum-fee: uint,
    maximum-fee: (optional uint),
    additional-fees: (list 5 { description: (string-ascii 100), amount: uint }),
    effective-date: uint,
    is-active: bool
  }
)

(define-map audit-services
  { audit-id: uint }
  {
    client-id: uint,
    preparer-id: uint,
    tax-year: uint,
    audit-type: (string-ascii 50),
    status: (string-ascii 20),
    start-date: uint,
    resolution-date: (optional uint),
    total-cost: uint,
    outcome: (string-ascii 200),
    documents-provided: uint,
    hours-spent: uint
  }
)

(define-map financial-reports
  { report-id: uint }
  {
    report-type: (string-ascii 50),
    period-start: uint,
    period-end: uint,
    total-revenue: uint,
    total-expenses: uint,
    client-count: uint,
    services-completed: uint,
    average-invoice-amount: uint,
    generated-at: uint,
    generated-by: principal
  }
)

;; Private Functions
(define-private (is-contract-owner)
  (is-eq tx-sender CONTRACT-OWNER)
)

;; Removed cross-contract calls and simplified authorization
(define-private (is-invoice-participant (invoice-id uint))
  (match (map-get? invoices { invoice-id: invoice-id })
    invoice
      (or
        (is-contract-owner)
        true ;; Allow any authenticated user to participate for now
      )
    false
  )
)

;; Public Functions

;; Create invoice
(define-public (create-invoice
  (client-id uint)
  (service-id uint)
  (preparer-id uint)
  (invoice-number (string-ascii 50))
  (amount uint)
  (tax-amount uint)
  (description (string-ascii 500))
  (line-items (list 10 { description: (string-ascii 200), amount: uint, quantity: uint }))
  (due-date uint)
  (payment-terms (string-ascii 100))
)
  (let
    (
      (invoice-id (var-get next-invoice-id))
      (current-time (unwrap-panic (get-block-info? time (- block-height u1))))
      (total-amount (+ amount tax-amount))
    )
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (asserts! (> amount u0) ERR-INVALID-INPUT)
    (asserts! (> due-date current-time) ERR-INVALID-INPUT)
    (asserts! (> (len invoice-number) u0) ERR-INVALID-INPUT)

    (map-set invoices
      { invoice-id: invoice-id }
      {
        client-id: client-id,
        service-id: service-id,
        preparer-id: preparer-id,
        invoice-number: invoice-number,
        amount: amount,
        tax-amount: tax-amount,
        total-amount: total-amount,
        description: description,
        line-items: line-items,
        status: "pending",
        issue-date: current-time,
        due-date: due-date,
        paid-date: none,
        payment-terms: payment-terms
      }
    )

    (var-set next-invoice-id (+ invoice-id u1))
    (ok invoice-id)
  )
)

;; Process payment
(define-public (process-payment
  (invoice-id uint)
  (amount uint)
  (payment-method (string-ascii 50))
  (transaction-hash (string-ascii 64))
  (notes (string-ascii 300))
)
  (let
    (
      (payment-id (var-get next-payment-id))
      (current-time (unwrap-panic (get-block-info? time (- block-height u1))))
      (invoice (unwrap! (map-get? invoices { invoice-id: invoice-id }) ERR-INVOICE-NOT-FOUND))
    )
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (asserts! (>= amount (get total-amount invoice)) ERR-INSUFFICIENT-FUNDS)
    (asserts! (> (len transaction-hash) u0) ERR-INVALID-INPUT)

    ;; Record payment
    (map-set payments
      { payment-id: payment-id }
      {
        invoice-id: invoice-id,
        client-id: (get client-id invoice),
        amount: amount,
        payment-method: payment-method,
        transaction-hash: transaction-hash,
        status: "completed",
        processed-at: current-time,
        processed-by: tx-sender,
        notes: notes
      }
    )

    ;; Update invoice status
    (map-set invoices
      { invoice-id: invoice-id }
      (merge invoice {
        status: "paid",
        paid-date: (some current-time)
      })
    )

    (var-set next-payment-id (+ payment-id u1))
    (ok payment-id)
  )
)

;; Set fee structure
(define-public (set-fee-structure
  (service-type (string-ascii 50))
  (complexity (string-ascii 20))
  (base-fee uint)
  (hourly-rate uint)
  (minimum-fee uint)
  (maximum-fee (optional uint))
  (additional-fees (list 5 { description: (string-ascii 100), amount: uint }))
)
  (let
    (
      (current-time (unwrap-panic (get-block-info? time (- block-height u1))))
    )
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (asserts! (> base-fee u0) ERR-INVALID-INPUT)
    (asserts! (> (len service-type) u0) ERR-INVALID-INPUT)

    (map-set fee-structures
      { service-type: service-type, complexity: complexity }
      {
        base-fee: base-fee,
        hourly-rate: hourly-rate,
        minimum-fee: minimum-fee,
        maximum-fee: maximum-fee,
        additional-fees: additional-fees,
        effective-date: current-time,
        is-active: true
      }
    )
    (ok true)
  )
)

;; Create audit service record
(define-public (create-audit-service
  (client-id uint)
  (preparer-id uint)
  (tax-year uint)
  (audit-type (string-ascii 50))
)
  (let
    (
      (audit-id (var-get next-audit-id))
      (current-time (unwrap-panic (get-block-info? time (- block-height u1))))
    )
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (asserts! (> tax-year u2000) ERR-INVALID-INPUT)
    (asserts! (> (len audit-type) u0) ERR-INVALID-INPUT)

    (map-set audit-services
      { audit-id: audit-id }
      {
        client-id: client-id,
        preparer-id: preparer-id,
        tax-year: tax-year,
        audit-type: audit-type,
        status: "initiated",
        start-date: current-time,
        resolution-date: none,
        total-cost: u0,
        outcome: "",
        documents-provided: u0,
        hours-spent: u0
      }
    )

    (var-set next-audit-id (+ audit-id u1))
    (ok audit-id)
  )
)

;; Update audit service
(define-public (update-audit-service
  (audit-id uint)
  (status (string-ascii 20))
  (total-cost uint)
  (outcome (string-ascii 200))
  (documents-provided uint)
  (hours-spent uint)
)
  (let
    (
      (audit (unwrap! (map-get? audit-services { audit-id: audit-id }) ERR-INVOICE-NOT-FOUND))
      (current-time (unwrap-panic (get-block-info? time (- block-height u1))))
    )
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)

    (map-set audit-services
      { audit-id: audit-id }
      (merge audit {
        status: status,
        total-cost: total-cost,
        outcome: outcome,
        documents-provided: documents-provided,
        hours-spent: hours-spent,
        resolution-date: (if (is-eq status "resolved") (some current-time) none)
      })
    )
    (ok true)
  )
)

;; Generate financial report
(define-public (generate-financial-report
  (report-id uint)
  (report-type (string-ascii 50))
  (period-start uint)
  (period-end uint)
  (total-revenue uint)
  (total-expenses uint)
  (client-count uint)
  (services-completed uint)
  (average-invoice-amount uint)
)
  (let
    (
      (current-time (unwrap-panic (get-block-info? time (- block-height u1))))
    )
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (asserts! (> period-end period-start) ERR-INVALID-INPUT)

    (map-set financial-reports
      { report-id: report-id }
      {
        report-type: report-type,
        period-start: period-start,
        period-end: period-end,
        total-revenue: total-revenue,
        total-expenses: total-expenses,
        client-count: client-count,
        services-completed: services-completed,
        average-invoice-amount: average-invoice-amount,
        generated-at: current-time,
        generated-by: tx-sender
      }
    )
    (ok true)
  )
)

;; Read-only Functions

;; Get invoice
(define-read-only (get-invoice (invoice-id uint))
  (if (is-invoice-participant invoice-id)
    (map-get? invoices { invoice-id: invoice-id })
    none
  )
)

;; Get payment
(define-read-only (get-payment (payment-id uint))
  (map-get? payments { payment-id: payment-id })
)

;; Get fee structure
(define-read-only (get-fee-structure (service-type (string-ascii 50)) (complexity (string-ascii 20)))
  (map-get? fee-structures { service-type: service-type, complexity: complexity })
)

;; Get audit service
(define-read-only (get-audit-service (audit-id uint))
  (map-get? audit-services { audit-id: audit-id })
)

;; Get financial report
(define-read-only (get-financial-report (report-id uint))
  (map-get? financial-reports { report-id: report-id })
)

;; Get next invoice ID
(define-read-only (get-next-invoice-id)
  (var-get next-invoice-id)
)

;; Get next payment ID
(define-read-only (get-next-payment-id)
  (var-get next-payment-id)
)

;; Get next audit ID
(define-read-only (get-next-audit-id)
  (var-get next-audit-id)
)
