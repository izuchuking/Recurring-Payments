;; Recurring Payment Protocol
;; A robust smart contract for managing recurring payments and subscriptions

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-SUBSCRIPTION-NOT-FOUND (err u101))
(define-constant ERR-SUBSCRIPTION-INACTIVE (err u102))
(define-constant ERR-PAYMENT-NOT-DUE (err u103))
(define-constant ERR-INSUFFICIENT-BALANCE (err u104))
(define-constant ERR-INVALID-AMOUNT (err u105))
(define-constant ERR-INVALID-INTERVAL (err u106))
(define-constant ERR-SUBSCRIPTION-PAUSED (err u107))
(define-constant ERR-SUBSCRIPTION-CANCELLED (err u108))
(define-constant ERR-ALREADY-PROCESSED (err u109))
(define-constant ERR-MAX-PAYMENTS-REACHED (err u110))
(define-constant ERR-TRANSFER-FAILED (err u111))
(define-constant ERR-INVALID-PRINCIPAL (err u112))
(define-constant ERR-INVALID-MAX-PAYMENTS (err u113))

;; Data Variables
(define-data-var subscription-nonce uint u0)
(define-data-var protocol-fee-percentage uint u50) ;; 0.5% = 50 basis points
(define-data-var protocol-fee-collector principal CONTRACT-OWNER)

;; Data Maps
(define-map subscriptions
    uint
    {
        subscriber: principal,
        recipient: principal,
        amount: uint,
        interval: uint,
        next-payment-due: uint,
        start-block: uint,
        total-payments: uint,
        max-payments: (optional uint),
        is-active: bool,
        is-paused: bool,
        last-payment-block: uint
    }
)

(define-map payment-history
    { subscription-id: uint, payment-number: uint }
    {
        amount: uint,
        block-height: uint,
        timestamp: uint,
        status: (string-ascii 20)
    }
)

(define-map subscriber-subscriptions
    principal
    (list 500 uint)
)

(define-map recipient-subscriptions
    principal
    (list 500 uint)
)

(define-map authorized-operators
    { subscriber: principal, operator: principal }
    bool
)

;; Read-Only Functions
(define-read-only (get-subscription (subscription-id uint))
    (map-get? subscriptions subscription-id)
)

(define-read-only (get-payment-record (subscription-id uint) (payment-number uint))
    (map-get? payment-history { subscription-id: subscription-id, payment-number: payment-number })
)

(define-read-only (get-subscriber-subscriptions (subscriber principal))
    (default-to (list) (map-get? subscriber-subscriptions subscriber))
)

(define-read-only (get-recipient-subscriptions (recipient principal))
    (default-to (list) (map-get? recipient-subscriptions recipient))
)

(define-read-only (is-payment-due (subscription-id uint))
    (match (map-get? subscriptions subscription-id)
        subscription
        (ok (and 
            (get is-active subscription)
            (not (get is-paused subscription))
            (>= stacks-block-height (get next-payment-due subscription))
            (match (get max-payments subscription)
                max-p (< (get total-payments subscription) max-p)
                true
            )
        ))
        ERR-SUBSCRIPTION-NOT-FOUND
    )
)

(define-read-only (get-protocol-fee (amount uint))
    (/ (* amount (var-get protocol-fee-percentage)) u10000)
)

(define-read-only (is-authorized-operator (subscriber principal) (operator principal))
    (default-to false (map-get? authorized-operators { subscriber: subscriber, operator: operator }))
)

(define-read-only (get-next-payment-amount (subscription-id uint))
    (match (map-get? subscriptions subscription-id)
        subscription (ok (get amount subscription))
        ERR-SUBSCRIPTION-NOT-FOUND
    )
)

(define-read-only (get-subscription-status (subscription-id uint))
    (match (map-get? subscriptions subscription-id)
        subscription
        (ok {
            is-active: (get is-active subscription),
            is-paused: (get is-paused subscription),
            payments-made: (get total-payments subscription),
            next-due: (get next-payment-due subscription)
        })
        ERR-SUBSCRIPTION-NOT-FOUND
    )
)

;; Private Functions
(define-private (add-to-subscriber-list (subscriber principal) (subscription-id uint))
    (let ((current-list (default-to (list) (map-get? subscriber-subscriptions subscriber))))
        (map-set subscriber-subscriptions subscriber (unwrap-panic (as-max-len? (append current-list subscription-id) u500)))
    )
)

(define-private (add-to-recipient-list (recipient principal) (subscription-id uint))
    (let ((current-list (default-to (list) (map-get? recipient-subscriptions recipient))))
        (map-set recipient-subscriptions recipient (unwrap-panic (as-max-len? (append current-list subscription-id) u500)))
    )
)

(define-private (record-payment (subscription-id uint) (payment-number uint) (amount uint) (status (string-ascii 20)))
    (map-set payment-history
        { subscription-id: subscription-id, payment-number: payment-number }
        {
            amount: amount,
            block-height: stacks-block-height,
            timestamp: stacks-block-height,
            status: status
        }
    )
)

;; Public Functions
(define-public (create-subscription 
    (recipient principal)
    (amount uint)
    (interval uint)
    (max-payments (optional uint))
)
    (let
        (
            (subscription-id (+ (var-get subscription-nonce) u1))
            (next-due (+ stacks-block-height interval))
        )
        (asserts! (> amount u0) ERR-INVALID-AMOUNT)
        (asserts! (> interval u0) ERR-INVALID-INTERVAL)
        (asserts! (not (is-eq tx-sender recipient)) ERR-NOT-AUTHORIZED)
        
        ;; Validate max-payments if provided
        (asserts! 
            (match max-payments
                max-p (> max-p u0)
                true
            )
            ERR-INVALID-MAX-PAYMENTS
        )
        
        (map-set subscriptions subscription-id
            {
                subscriber: tx-sender,
                recipient: recipient,
                amount: amount,
                interval: interval,
                next-payment-due: next-due,
                start-block: stacks-block-height,
                total-payments: u0,
                max-payments: max-payments,
                is-active: true,
                is-paused: false,
                last-payment-block: u0
            }
        )
        
        (add-to-subscriber-list tx-sender subscription-id)
        (add-to-recipient-list recipient subscription-id)
        (var-set subscription-nonce subscription-id)
        
        (ok subscription-id)
    )
)

(define-public (execute-payment (subscription-id uint))
    (let
        (
            (subscription (unwrap! (map-get? subscriptions subscription-id) ERR-SUBSCRIPTION-NOT-FOUND))
            (subscriber (get subscriber subscription))
            (recipient (get recipient subscription))
            (amount (get amount subscription))
            (payment-number (+ (get total-payments subscription) u1))
            (protocol-fee (get-protocol-fee amount))
            (recipient-amount (- amount protocol-fee))
        )
        (asserts! (get is-active subscription) ERR-SUBSCRIPTION-INACTIVE)
        (asserts! (not (get is-paused subscription)) ERR-SUBSCRIPTION-PAUSED)
        (asserts! (>= stacks-block-height (get next-payment-due subscription)) ERR-PAYMENT-NOT-DUE)
        (asserts! 
            (match (get max-payments subscription)
                max-p (< (get total-payments subscription) max-p)
                true
            )
            ERR-MAX-PAYMENTS-REACHED
        )
        
        ;; Transfer payment to recipient
        (unwrap! (stx-transfer? recipient-amount subscriber recipient) ERR-TRANSFER-FAILED)
        
        ;; Transfer protocol fee
        (if (> protocol-fee u0)
            (unwrap! (stx-transfer? protocol-fee subscriber (var-get protocol-fee-collector)) ERR-TRANSFER-FAILED)
            true
        )
        
        ;; Update subscription
        (map-set subscriptions subscription-id
            (merge subscription {
                total-payments: payment-number,
                next-payment-due: (+ (get next-payment-due subscription) (get interval subscription)),
                last-payment-block: stacks-block-height
            })
        )
        
        ;; Record payment
        (record-payment subscription-id payment-number amount "SUCCESS")
        
        (ok { payment-number: payment-number, amount: amount })
    )
)

(define-public (cancel-subscription (subscription-id uint))
    (let
        (
            (subscription (unwrap! (map-get? subscriptions subscription-id) ERR-SUBSCRIPTION-NOT-FOUND))
        )
        (asserts! 
            (or 
                (is-eq tx-sender (get subscriber subscription))
                (is-eq tx-sender (get recipient subscription))
                (is-authorized-operator (get subscriber subscription) tx-sender)
            )
            ERR-NOT-AUTHORIZED
        )
        (asserts! (get is-active subscription) ERR-SUBSCRIPTION-INACTIVE)
        
        (map-set subscriptions subscription-id
            (merge subscription { is-active: false })
        )
        
        (ok true)
    )
)

(define-public (pause-subscription (subscription-id uint))
    (let
        (
            (subscription (unwrap! (map-get? subscriptions subscription-id) ERR-SUBSCRIPTION-NOT-FOUND))
        )
        (asserts! 
            (or 
                (is-eq tx-sender (get subscriber subscription))
                (is-authorized-operator (get subscriber subscription) tx-sender)
            )
            ERR-NOT-AUTHORIZED
        )
        (asserts! (get is-active subscription) ERR-SUBSCRIPTION-INACTIVE)
        (asserts! (not (get is-paused subscription)) ERR-SUBSCRIPTION-PAUSED)
        
        (map-set subscriptions subscription-id
            (merge subscription { is-paused: true })
        )
        
        (ok true)
    )
)

(define-public (resume-subscription (subscription-id uint))
    (let
        (
            (subscription (unwrap! (map-get? subscriptions subscription-id) ERR-SUBSCRIPTION-NOT-FOUND))
            (blocks-paused (- stacks-block-height (get last-payment-block subscription)))
        )
        (asserts! 
            (or 
                (is-eq tx-sender (get subscriber subscription))
                (is-authorized-operator (get subscriber subscription) tx-sender)
            )
            ERR-NOT-AUTHORIZED
        )
        (asserts! (get is-active subscription) ERR-SUBSCRIPTION-INACTIVE)
        (asserts! (get is-paused subscription) ERR-NOT-AUTHORIZED)
        
        (map-set subscriptions subscription-id
            (merge subscription {
                is-paused: false,
                next-payment-due: (+ stacks-block-height (get interval subscription))
            })
        )
        
        (ok true)
    )
)

(define-public (update-subscription-amount (subscription-id uint) (new-amount uint))
    (let
        (
            (subscription (unwrap! (map-get? subscriptions subscription-id) ERR-SUBSCRIPTION-NOT-FOUND))
        )
        (asserts! (is-eq tx-sender (get subscriber subscription)) ERR-NOT-AUTHORIZED)
        (asserts! (> new-amount u0) ERR-INVALID-AMOUNT)
        (asserts! (get is-active subscription) ERR-SUBSCRIPTION-INACTIVE)
        
        (map-set subscriptions subscription-id
            (merge subscription { amount: new-amount })
        )
        
        (ok true)
    )
)

(define-public (authorize-operator (operator principal))
    (begin
        (asserts! (not (is-eq tx-sender operator)) ERR-NOT-AUTHORIZED)
        (map-set authorized-operators 
            { subscriber: tx-sender, operator: operator }
            true
        )
        (ok true)
    )
)

(define-public (revoke-operator (operator principal))
    (begin
        ;; Validate operator is not the caller
        (asserts! (not (is-eq tx-sender operator)) ERR-INVALID-PRINCIPAL)
        
        (map-delete authorized-operators { subscriber: tx-sender, operator: operator })
        (ok true)
    )
)

;; Admin Functions
(define-public (set-protocol-fee (new-fee uint))
    (begin
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
        (asserts! (<= new-fee u1000) ERR-INVALID-AMOUNT) ;; Max 10%
        (var-set protocol-fee-percentage new-fee)
        (ok true)
    )
)

(define-public (set-fee-collector (new-collector principal))
    (begin
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
        ;; Validate new collector is not the contract owner
        (asserts! (not (is-eq new-collector CONTRACT-OWNER)) ERR-INVALID-PRINCIPAL)
        
        (var-set protocol-fee-collector new-collector)
        (ok true)
    )
)

(define-public (emergency-cancel (subscription-id uint))
    (let
        (
            (subscription (unwrap! (map-get? subscriptions subscription-id) ERR-SUBSCRIPTION-NOT-FOUND))
        )
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
        ;; Validate subscription ID
        (asserts! (> subscription-id u0) ERR-SUBSCRIPTION-NOT-FOUND)
        
        (map-set subscriptions subscription-id
            (merge subscription { is-active: false })
        )
        
        (ok true)
    )
)