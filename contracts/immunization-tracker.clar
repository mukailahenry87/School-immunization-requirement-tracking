;; title: immunization-tracker
;; version: 1.0.0
;; summary: Verify vaccination records, process exemption requests, track compliance, notify parents, and ensure state requirements
;; description: A comprehensive smart contract for managing student immunization records, tracking compliance with state requirements,
;;              processing medical and religious exemptions, and coordinating parent notifications.

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-authorized (err u101))
(define-constant err-student-not-found (err u102))
(define-constant err-vaccine-not-found (err u103))
(define-constant err-exemption-not-found (err u104))
(define-constant err-already-exists (err u105))
(define-constant err-invalid-status (err u106))
(define-constant err-invalid-exemption-type (err u107))

;; Exemption types
(define-constant exemption-type-medical u1)
(define-constant exemption-type-religious u2)

;; Compliance status
(define-constant status-compliant u1)
(define-constant status-pending u2)
(define-constant status-non-compliant u3)
(define-constant status-exempted u4)

;; Data Variables
(define-data-var student-counter uint u0)
(define-data-var vaccine-record-counter uint u0)
(define-data-var exemption-counter uint u0)
(define-data-var notification-counter uint u0)

;; Data Maps

;; Student information
(define-map students
  { student-id: uint }
  {
    first-name: (string-ascii 50),
    last-name: (string-ascii 50),
    date-of-birth: uint,
    grade-level: uint,
    parent-address: principal,
    compliance-status: uint,
    registered-at: uint,
    updated-at: uint
  }
)

;; Vaccination records
(define-map vaccination-records
  { record-id: uint }
  {
    student-id: uint,
    vaccine-name: (string-ascii 100),
    vaccine-type: (string-ascii 50),
    dose-number: uint,
    administration-date: uint,
    provider-name: (string-ascii 100),
    lot-number: (string-ascii 50),
    recorded-by: principal,
    recorded-at: uint
  }
)

;; Student vaccine index (student-id -> list of record-ids)
(define-map student-vaccines
  { student-id: uint }
  { record-ids: (list 50 uint) }
)

;; Exemption requests
(define-map exemptions
  { exemption-id: uint }
  {
    student-id: uint,
    exemption-type: uint,
    reason: (string-ascii 500),
    documentation-hash: (string-ascii 64),
    requested-by: principal,
    requested-at: uint,
    approved: bool,
    approved-by: (optional principal),
    approved-at: (optional uint),
    expiration-date: (optional uint)
  }
)

;; State requirements
(define-map state-requirements
  { state-code: (string-ascii 2), grade-level: uint }
  {
    required-vaccines: (list 20 (string-ascii 50)),
    deadline: uint,
    updated-by: principal,
    updated-at: uint
  }
)

;; Parent notifications
(define-map notifications
  { notification-id: uint }
  {
    student-id: uint,
    parent-address: principal,
    message: (string-ascii 500),
    notification-type: (string-ascii 50),
    sent-at: uint,
    read: bool
  }
)

;; Administrator access control
(define-map administrators
  { admin-address: principal }
  { authorized: bool, added-at: uint }
)

;; Private Functions

(define-private (is-administrator (address principal))
  (or 
    (is-eq address contract-owner)
    (default-to false (get authorized (map-get? administrators { admin-address: address })))
  )
)

(define-private (calculate-compliance-status (student-id uint))
  (let
    (
      (student (unwrap! (map-get? students { student-id: student-id }) status-non-compliant))
      (exemption-exists (is-some (map-get? exemptions { exemption-id: student-id })))
    )
    (if exemption-exists
      status-exempted
      status-pending
    )
  )
)

;; Public Functions

;; Register a new student
(define-public (register-student 
  (first-name (string-ascii 50))
  (last-name (string-ascii 50))
  (date-of-birth uint)
  (grade-level uint)
  (parent-address principal))
  (let
    (
      (new-student-id (+ (var-get student-counter) u1))
    )
    (asserts! (is-administrator tx-sender) err-not-authorized)
    (map-set students
      { student-id: new-student-id }
      {
        first-name: first-name,
        last-name: last-name,
        date-of-birth: date-of-birth,
        grade-level: grade-level,
        parent-address: parent-address,
        compliance-status: status-pending,
        registered-at: stacks-block-height,
        updated-at: stacks-block-height
      }
    )
    (var-set student-counter new-student-id)
    (ok new-student-id)
  )
)

;; Add vaccination record
(define-public (add-vaccination-record
  (student-id uint)
  (vaccine-name (string-ascii 100))
  (vaccine-type (string-ascii 50))
  (dose-number uint)
  (administration-date uint)
  (provider-name (string-ascii 100))
  (lot-number (string-ascii 50)))
  (let
    (
      (new-record-id (+ (var-get vaccine-record-counter) u1))
      (student (unwrap! (map-get? students { student-id: student-id }) err-student-not-found))
      (existing-records (default-to { record-ids: (list) } (map-get? student-vaccines { student-id: student-id })))
    )
    (asserts! (is-administrator tx-sender) err-not-authorized)
    (map-set vaccination-records
      { record-id: new-record-id }
      {
        student-id: student-id,
        vaccine-name: vaccine-name,
        vaccine-type: vaccine-type,
        dose-number: dose-number,
        administration-date: administration-date,
        provider-name: provider-name,
        lot-number: lot-number,
        recorded-by: tx-sender,
        recorded-at: stacks-block-height
      }
    )
    (map-set student-vaccines
      { student-id: student-id }
      { record-ids: (unwrap-panic (as-max-len? (append (get record-ids existing-records) new-record-id) u50)) }
    )
    (var-set vaccine-record-counter new-record-id)
    (map-set students
      { student-id: student-id }
      (merge student { updated-at: stacks-block-height })
    )
    (ok new-record-id)
  )
)

;; Submit exemption request
(define-public (submit-exemption
  (student-id uint)
  (exemption-type uint)
  (reason (string-ascii 500))
  (documentation-hash (string-ascii 64))
  (expiration-date (optional uint)))
  (let
    (
      (new-exemption-id (+ (var-get exemption-counter) u1))
      (student (unwrap! (map-get? students { student-id: student-id }) err-student-not-found))
    )
    (asserts! 
      (or (is-eq tx-sender (get parent-address student)) (is-administrator tx-sender))
      err-not-authorized
    )
    (asserts! 
      (or (is-eq exemption-type exemption-type-medical) (is-eq exemption-type exemption-type-religious))
      err-invalid-exemption-type
    )
    (map-set exemptions
      { exemption-id: new-exemption-id }
      {
        student-id: student-id,
        exemption-type: exemption-type,
        reason: reason,
        documentation-hash: documentation-hash,
        requested-by: tx-sender,
        requested-at: stacks-block-height,
        approved: false,
        approved-by: none,
        approved-at: none,
        expiration-date: expiration-date
      }
    )
    (var-set exemption-counter new-exemption-id)
    (ok new-exemption-id)
  )
)

;; Approve exemption
(define-public (approve-exemption (exemption-id uint))
  (let
    (
      (exemption (unwrap! (map-get? exemptions { exemption-id: exemption-id }) err-exemption-not-found))
      (student-id (get student-id exemption))
      (student (unwrap! (map-get? students { student-id: student-id }) err-student-not-found))
    )
    (asserts! (is-administrator tx-sender) err-not-authorized)
    (map-set exemptions
      { exemption-id: exemption-id }
      (merge exemption {
        approved: true,
        approved-by: (some tx-sender),
        approved-at: (some stacks-block-height)
      })
    )
    (map-set students
      { student-id: student-id }
      (merge student { compliance-status: status-exempted, updated-at: stacks-block-height })
    )
    (ok true)
  )
)

;; Update compliance status
(define-public (update-compliance-status (student-id uint) (new-status uint))
  (let
    (
      (student (unwrap! (map-get? students { student-id: student-id }) err-student-not-found))
    )
    (asserts! (is-administrator tx-sender) err-not-authorized)
    (asserts! 
      (or 
        (is-eq new-status status-compliant)
        (or (is-eq new-status status-pending) (is-eq new-status status-non-compliant))
      )
      err-invalid-status
    )
    (map-set students
      { student-id: student-id }
      (merge student { compliance-status: new-status, updated-at: stacks-block-height })
    )
    (ok true)
  )
)

;; Send notification to parent
(define-public (send-notification
  (student-id uint)
  (message (string-ascii 500))
  (notification-type (string-ascii 50)))
  (let
    (
      (new-notification-id (+ (var-get notification-counter) u1))
      (student (unwrap! (map-get? students { student-id: student-id }) err-student-not-found))
      (parent-address (get parent-address student))
    )
    (asserts! (is-administrator tx-sender) err-not-authorized)
    (map-set notifications
      { notification-id: new-notification-id }
      {
        student-id: student-id,
        parent-address: parent-address,
        message: message,
        notification-type: notification-type,
        sent-at: stacks-block-height,
        read: false
      }
    )
    (var-set notification-counter new-notification-id)
    (ok new-notification-id)
  )
)

;; Add administrator
(define-public (add-administrator (new-admin principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set administrators
      { admin-address: new-admin }
      { authorized: true, added-at: stacks-block-height }
    )
    (ok true)
  )
)

;; Read-only Functions

(define-read-only (get-student (student-id uint))
  (map-get? students { student-id: student-id })
)

(define-read-only (get-vaccination-record (record-id uint))
  (map-get? vaccination-records { record-id: record-id })
)

(define-read-only (get-student-vaccines (student-id uint))
  (map-get? student-vaccines { student-id: student-id })
)

(define-read-only (get-exemption (exemption-id uint))
  (map-get? exemptions { exemption-id: exemption-id })
)

(define-read-only (get-notification (notification-id uint))
  (map-get? notifications { notification-id: notification-id })
)

(define-read-only (get-student-counter)
  (ok (var-get student-counter))
)

(define-read-only (get-vaccine-record-counter)
  (ok (var-get vaccine-record-counter))
)

(define-read-only (is-admin (address principal))
  (ok (is-administrator address))
)

