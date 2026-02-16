# Recurring Payment Protocol

A robust Clarity smart contract for managing recurring payments and subscriptions on the Stacks blockchain.

## Overview

This smart contract enables users to create and manage subscription-based payment systems with configurable intervals, amounts, and payment limits. It includes features for pausing, resuming, and canceling subscriptions, along with operator delegation and protocol fee collection.

## Features

- Create recurring payment subscriptions with customizable intervals and amounts
- Execute payments automatically when due
- Pause and resume subscriptions
- Cancel subscriptions (by subscriber or recipient)
- Update subscription amounts
- Delegate payment execution to authorized operators
- Protocol fee collection (default 0.5%)
- Comprehensive payment history tracking
- Maximum payment limits per subscription
- Emergency cancellation by contract owner

## Constants

### Error Codes

| Code | Constant | Description |
|------|----------|-------------|
| u100 | ERR-NOT-AUTHORIZED | Unauthorized access attempt |
| u101 | ERR-SUBSCRIPTION-NOT-FOUND | Subscription does not exist |
| u102 | ERR-SUBSCRIPTION-INACTIVE | Subscription is not active |
| u103 | ERR-PAYMENT-NOT-DUE | Payment is not yet due |
| u104 | ERR-INSUFFICIENT-BALANCE | Insufficient balance for payment |
| u105 | ERR-INVALID-AMOUNT | Invalid payment amount |
| u106 | ERR-INVALID-INTERVAL | Invalid payment interval |
| u107 | ERR-SUBSCRIPTION-PAUSED | Subscription is paused |
| u108 | ERR-SUBSCRIPTION-CANCELLED | Subscription is cancelled |
| u109 | ERR-ALREADY-PROCESSED | Payment already processed |
| u110 | ERR-MAX-PAYMENTS-REACHED | Maximum payments reached |
| u111 | ERR-TRANSFER-FAILED | STX transfer failed |
| u112 | ERR-INVALID-PRINCIPAL | Invalid principal provided |
| u113 | ERR-INVALID-MAX-PAYMENTS | Invalid max payments value |

### Protocol Configuration

- **CONTRACT-OWNER**: Set to the deployer's address
- **Default Protocol Fee**: 0.5% (50 basis points)
- **Maximum Protocol Fee**: 10% (1000 basis points)

## Data Structures

### Subscription

```clarity
{
    subscriber: principal,           // Account making recurring payments
    recipient: principal,            // Account receiving payments
    amount: uint,                    // Payment amount per interval
    interval: uint,                  // Blocks between payments
    next-payment-due: uint,          // Block height when next payment is due
    start-block: uint,               // Block when subscription was created
    total-payments: uint,            // Number of payments made
    max-payments: (optional uint),   // Optional limit on total payments
    is-active: bool,                 // Whether subscription is active
    is-paused: bool,                 // Whether subscription is paused
    last-payment-block: uint         // Block height of last payment
}
```

### Payment History

```clarity
{
    amount: uint,                    // Payment amount
    block-height: uint,              // Block when payment was made
    timestamp: uint,                 // Timestamp of payment
    status: (string-ascii 20)        // Payment status ("SUCCESS", etc.)
}
```

## Read-Only Functions

### get-subscription

Retrieves subscription details by ID.

```clarity
(get-subscription (subscription-id uint))
```

### get-payment-record

Retrieves a specific payment record.

```clarity
(get-payment-record (subscription-id uint) (payment-number uint))
```

### get-subscriber-subscriptions

Returns list of subscription IDs for a subscriber.

```clarity
(get-subscriber-subscriptions (subscriber principal))
```

### get-recipient-subscriptions

Returns list of subscription IDs for a recipient.

```clarity
(get-recipient-subscriptions (recipient principal))
```

### is-payment-due

Checks if a payment is currently due.

```clarity
(is-payment-due (subscription-id uint))
```

### get-protocol-fee

Calculates the protocol fee for a given amount.

```clarity
(get-protocol-fee (amount uint))
```

### is-authorized-operator

Checks if an operator is authorized for a subscriber.

```clarity
(is-authorized-operator (subscriber principal) (operator principal))
```

### get-next-payment-amount

Returns the next payment amount for a subscription.

```clarity
(get-next-payment-amount (subscription-id uint))
```

### get-subscription-status

Returns current status information for a subscription.

```clarity
(get-subscription-status (subscription-id uint))
```

## Public Functions

### create-subscription

Creates a new recurring payment subscription.

```clarity
(create-subscription 
    (recipient principal)
    (amount uint)
    (interval uint)
    (max-payments (optional uint))
)
```

**Parameters:**
- `recipient`: Principal receiving the payments
- `amount`: STX amount per payment (in microSTX)
- `interval`: Number of blocks between payments
- `max-payments`: Optional limit on total payments

**Returns:** Subscription ID

**Requirements:**
- Amount must be greater than 0
- Interval must be greater than 0
- Subscriber cannot be the recipient
- If max-payments is provided, it must be greater than 0

### execute-payment

Executes a payment for a subscription.

```clarity
(execute-payment (subscription-id uint))
```

**Requirements:**
- Subscription must be active and not paused
- Payment must be due (current block >= next-payment-due)
- Maximum payments not yet reached
- Subscriber must have sufficient balance

**Process:**
1. Calculates protocol fee
2. Transfers payment amount minus fee to recipient
3. Transfers protocol fee to fee collector
4. Updates subscription state
5. Records payment in history

### cancel-subscription

Cancels a subscription permanently.

```clarity
(cancel-subscription (subscription-id uint))
```

**Authorized callers:**
- Subscriber
- Recipient
- Authorized operators

### pause-subscription

Pauses a subscription temporarily.

```clarity
(pause-subscription (subscription-id uint))
```

**Authorized callers:**
- Subscriber
- Authorized operators

### resume-subscription

Resumes a paused subscription.

```clarity
(resume-subscription (subscription-id uint))
```

**Authorized callers:**
- Subscriber
- Authorized operators

**Note:** Next payment due is recalculated from current block height.

### update-subscription-amount

Updates the payment amount for a subscription.

```clarity
(update-subscription-amount (subscription-id uint) (new-amount uint))
```

**Authorized callers:**
- Subscriber only

**Requirements:**
- New amount must be greater than 0
- Subscription must be active

### authorize-operator

Grants an operator permission to manage subscriptions.

```clarity
(authorize-operator (operator principal))
```

**Requirements:**
- Operator cannot be the caller

### revoke-operator

Revokes operator permissions.

```clarity
(revoke-operator (operator principal))
```

**Requirements:**
- Operator cannot be the caller

## Admin Functions

### set-protocol-fee

Updates the protocol fee percentage.

```clarity
(set-protocol-fee (new-fee uint))
```

**Authorized callers:**
- Contract owner only

**Requirements:**
- Fee cannot exceed 1000 basis points (10%)

### set-fee-collector

Updates the protocol fee collector address.

```clarity
(set-fee-collector (new-collector principal))
```

**Authorized callers:**
- Contract owner only

**Requirements:**
- New collector cannot be the contract owner

### emergency-cancel

Emergency cancellation of any subscription.

```clarity
(emergency-cancel (subscription-id uint))
```

**Authorized callers:**
- Contract owner only

**Requirements:**
- Subscription ID must be greater than 0