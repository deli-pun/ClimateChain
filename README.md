# ClimateChain

Climate project prioritization protocol with on-chain impact assessment oracles and transparent fund distribution.

ClimateChain is a Clarity smart contract deployed on the Stacks blockchain that enables communities, DAOs, and climate funds to register climate initiatives, collect tamper-proof impact scores from an authorized oracle network, and distribute STX funding proportionally to the projects that demonstrate the highest verified impact.

---

## Table of Contents

- [Features](#features)
- [Technical Specifications](#technical-specifications)
- [Installation](#installation)
- [Usage Examples](#usage-examples)
- [Contract Functions](#contract-functions)
  - [Admin Functions](#admin-functions)
  - [Project Functions](#project-functions)
  - [Oracle Assessment Functions](#oracle-assessment-functions)
  - [Funding Functions](#funding-functions)
  - [Read-Only Functions](#read-only-functions)
- [Deployment Guide](#deployment-guide)
- [Security Notes](#security-notes)

---

## Features

**Decentralized Oracle Impact Scoring**
An admin-curated set of authorized oracle principals independently submit impact scores (1-100) for each registered project. Each oracle may assess a given project exactly once, preventing double-scoring. The protocol accepts any number of oracles and enforces a configurable minimum assessment threshold before a project may receive funding.

**Tamper-Proof Assessment Records**
Every oracle assessment is written to an immutable on-chain map keyed by `(oracle, project-id)`. Once submitted, scores cannot be modified or deleted, providing a permanent, auditable record of all evaluations.

**Aggregate Impact Score Calculation**
After each oracle submission, the contract recalculates the project's aggregate impact score using integer fixed-point arithmetic (score stored as `score-sum * 100 / oracle-submissions`), avoiding floating-point imprecision inherent to integer-only environments. The global `total-impact-score` variable is updated atomically on every submission.

**Proportional Fund Distribution**
The shared STX funding pool is distributed to projects in direct proportion to their aggregated impact scores relative to the global total. A project's payout is calculated as:

```
payout = (project-impact-score / total-impact-score) * funding-pool
```

This mechanism ensures that projects with higher verified impact receive larger allocations, creating a merit-based allocation engine.

**Open Deposit, Controlled Distribution**
Any principal may deposit STX into the shared funding pool. Only the admin may trigger distributions, ensuring that fund releases happen only after governance review, not automatically.

**Project Lifecycle Management**
Project owners or the admin can activate or deactivate projects at any time. Inactive projects are excluded from assessments and fund distributions, allowing graceful handling of projects that are cancelled, completed, or under review.

**Role-Based Access Control**
Three distinct roles govern contract operations: the admin (governance, oracle management, fund distribution), authorized oracles (impact scoring), and project owners (project registration and status management). Each function enforces strict role checks.

**Emergency Fund Recovery**
The admin can withdraw any amount from the funding pool at any time via `admin-withdraw`, providing a safety mechanism in the event of incorrect deposits or protocol emergencies.

**Off-Chain Enumeration Support**
A `project-owner-index` reverse-lookup map allows off-chain indexers and front-ends to enumerate all projects associated with a given owner without requiring a full chain scan.

---

## Technical Specifications

| Property | Value |
|---|---|
| Blockchain | Stacks |
| Smart Contract Language | Clarity 3 |
| Epoch | Latest |
| Contract Name | `ClimateChain` |
| Contract File | `ClimateChain_contract/contracts/ClimateChain.clar` |
| Version | 1.0.0 |
| Native Token | STX (denominated in micro-STX, 1 STX = 1,000,000 uSTX) |
| Impact Score Range | 1 to 100 (inclusive) |
| Score Precision | Fixed-point integer: stored as `score-sum * 100 / oracle-count` |
| Default Min Oracles | 1 |
| Test Framework | Vitest 3.2.4 with Clarinet SDK |

**Dependencies**

| Package | Version |
|---|---|
| `@hirosystems/clarinet-sdk` | ^3.6.0 |
| `@stacks/transactions` | ^7.2.0 |
| `vitest` | ^3.2.4 |

**Error Codes**

| Constant | Code | Meaning |
|---|---|---|
| `ERR-NOT-AUTHORIZED` | `u100` | Caller lacks the required role |
| `ERR-PROJECT-NOT-FOUND` | `u101` | No project exists with the given ID |
| `ERR-ORACLE-NOT-FOUND` | `u102` | No oracle record found for the given principal |
| `ERR-ALREADY-EXISTS` | `u103` | Oracle is already registered |
| `ERR-INVALID-SCORE` | `u104` | Score is outside the 1-100 range |
| `ERR-INVALID-AMOUNT` | `u105` | Amount is zero or negative |
| `ERR-INSUFFICIENT-FUNDS` | `u106` | Pool balance is too low for the requested operation |
| `ERR-PROJECT-INACTIVE` | `u107` | Project is deactivated |
| `ERR-ALREADY-ASSESSED` | `u108` | Oracle has already submitted a score for this project |
| `ERR-NOT-ENOUGH-ORACLES` | `u109` | Project has not reached the minimum assessment threshold |
| `ERR-INVALID-INPUT` | `u110` | General input validation failure (empty string, zero count) |

---

## Installation

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) (latest version recommended)
- [Node.js](https://nodejs.org/) v18 or higher
- [npm](https://www.npmjs.com/) v9 or higher

### Clone the Repository

```bash
git clone https://github.com/your-org/ClimateChain.git
cd ClimateChain/ClimateChain_contract
```

### Install Node.js Dependencies

```bash
npm install
```

### Verify the Clarinet Project

```bash
clarinet check
```

A successful check confirms that the contract compiles without errors under Clarity 3.

### Run the Test Suite

```bash
npm test
```

To generate a coverage and cost report:

```bash
npm run test:report
```

To run tests in watch mode during development:

```bash
npm run test:watch
```

---

## Usage Examples

The examples below use the Clarinet console (`clarinet console`) against a local simnet. All amounts are in micro-STX.

### 1. Authorize an Oracle

Only the admin (the deployer by default) can authorize oracles.

```clarity
(contract-call? .ClimateChain authorize-oracle 'ST1SJ3DTE5DN7X54YDH5D64R3BCB6A2AG2ZQ8YPD5)
```

### 2. Register a Climate Project

Any principal can register a project. The function returns the assigned project ID.

```clarity
(contract-call? .ClimateChain register-project
  "Reforestation Initiative Alpha"
  "Planting 500,000 trees across degraded land in the Amazon basin by 2027.")
```

### 3. Submit an Oracle Assessment

The authorized oracle submits a score between 1 and 100. Each oracle can assess each project once.

```clarity
(contract-call? .ClimateChain submit-assessment u1 u87)
```

### 4. Check a Project's Current Impact Score

```clarity
(contract-call? .ClimateChain get-project u1)
```

Returns the full project record including `impact-score`, `oracle-submissions`, and `funding-received`.

### 5. Preview a Project's Distribution Amount

Calculate what a project would receive given the current pool and scores, without mutating state.

```clarity
(contract-call? .ClimateChain calculate-distribution u1)
```

### 6. Deposit Funds into the Pool

Any principal can deposit STX. This example deposits 100 STX (100,000,000 uSTX).

```clarity
(contract-call? .ClimateChain deposit-funds u100000000)
```

### 7. Distribute Funds to a Project

Only the admin can call this. The project must be active and have met the minimum oracle threshold.

```clarity
(contract-call? .ClimateChain distribute-funds u1)
```

### 8. Set Minimum Oracle Threshold

Require at least 3 oracle assessments before a project is eligible for distribution.

```clarity
(contract-call? .ClimateChain set-min-oracles u3)
```

### 9. Deactivate a Project

The project owner or admin can deactivate a project.

```clarity
(contract-call? .ClimateChain set-project-status u1 false)
```

---

## Contract Functions

### Admin Functions

---

#### `set-admin`

Transfers the admin role to a new principal. Only the current admin may call this function.

```clarity
(define-public (set-admin (new-admin principal)) ...)
```

| Parameter | Type | Description |
|---|---|---|
| `new-admin` | `principal` | The principal to receive the admin role |

**Returns:** `(ok principal)` on success, `(err u100)` if caller is not admin.

**Access:** Admin only.

---

#### `set-min-oracles`

Sets the minimum number of oracle assessments a project must receive before it becomes eligible for fund distribution. Must be greater than zero.

```clarity
(define-public (set-min-oracles (min-count uint)) ...)
```

| Parameter | Type | Description |
|---|---|---|
| `min-count` | `uint` | Minimum oracle submissions required (must be > 0) |

**Returns:** `(ok uint)` on success, `(err u100)` if not admin, `(err u110)` if `min-count` is zero.

**Access:** Admin only.

---

#### `authorize-oracle`

Registers a principal as an authorized oracle. The principal must not already exist in the oracle registry.

```clarity
(define-public (authorize-oracle (oracle principal)) ...)
```

| Parameter | Type | Description |
|---|---|---|
| `oracle` | `principal` | The principal to authorize as an oracle |

**Returns:** `(ok principal)` on success, `(err u100)` if not admin, `(err u103)` if already registered.

**Access:** Admin only.

---

#### `revoke-oracle`

Revokes an oracle's authorization. The oracle record is retained in the map with `authorized` set to `false`, preserving the historical assessment record. The `oracle-count` variable is decremented.

```clarity
(define-public (revoke-oracle (oracle principal)) ...)
```

| Parameter | Type | Description |
|---|---|---|
| `oracle` | `principal` | The oracle principal to revoke |

**Returns:** `(ok principal)` on success, `(err u100)` if not admin or oracle already revoked, `(err u102)` if oracle not found.

**Access:** Admin only.

---

### Project Functions

---

#### `register-project`

Registers a new climate project. The calling principal becomes the project owner. Returns the auto-incremented project ID. Both `name` and `description` must be non-empty strings.

```clarity
(define-public (register-project
    (name        (string-ascii 64))
    (description (string-ascii 256))) ...)
```

| Parameter | Type | Max Length | Description |
|---|---|---|---|
| `name` | `string-ascii` | 64 chars | Short project name |
| `description` | `string-ascii` | 256 chars | Detailed project description |

**Returns:** `(ok uint)` containing the new project ID, `(err u110)` if either field is empty.

**Access:** Any principal.

**Side effects:** Increments `project-count`, writes to `projects` map and `project-owner-index` map.

---

#### `set-project-status`

Activates or deactivates a project. Deactivated projects cannot receive oracle assessments or fund distributions.

```clarity
(define-public (set-project-status (project-id uint) (active bool)) ...)
```

| Parameter | Type | Description |
|---|---|---|
| `project-id` | `uint` | The ID of the project to update |
| `active` | `bool` | `true` to activate, `false` to deactivate |

**Returns:** `(ok bool)` on success, `(err u101)` if project not found, `(err u100)` if caller is neither the project owner nor admin.

**Access:** Project owner or admin.

---

### Oracle Assessment Functions

---

#### `submit-assessment`

Submits an impact score for a project. The caller must be an authorized oracle, the project must be active, the score must be between 1 and 100 inclusive, and the oracle must not have previously assessed this project.

After each submission, the contract recalculates the project's aggregate impact score and updates the global `total-impact-score` accordingly.

```clarity
(define-public (submit-assessment (project-id uint) (score uint)) ...)
```

| Parameter | Type | Description |
|---|---|---|
| `project-id` | `uint` | The ID of the project to assess |
| `score` | `uint` | Impact score between 1 and 100 inclusive |

**Returns:** `(ok uint)` containing the submitted score on success.

| Error | Code | Condition |
|---|---|---|
| `ERR-PROJECT-NOT-FOUND` | `u101` | Project ID does not exist |
| `ERR-NOT-AUTHORIZED` | `u100` | Caller is not an authorized oracle |
| `ERR-PROJECT-INACTIVE` | `u107` | Project is deactivated |
| `ERR-INVALID-SCORE` | `u104` | Score is outside 1-100 range |
| `ERR-ALREADY-ASSESSED` | `u108` | Oracle already assessed this project |

**Score Aggregation Formula:**

```
new-score = (score-sum + new-oracle-score) * 100 / oracle-submissions
```

The factor of 100 provides two decimal places of fixed-point precision without requiring floating-point arithmetic.

**Access:** Authorized oracles only.

---

### Funding Functions

---

#### `deposit-funds`

Transfers micro-STX from the caller to the contract's funding pool. Amount must be greater than zero. The internal `funding-pool` variable is incremented to track the balance.

```clarity
(define-public (deposit-funds (amount uint)) ...)
```

| Parameter | Type | Description |
|---|---|---|
| `amount` | `uint` | Amount in micro-STX to deposit (must be > 0) |

**Returns:** `(ok uint)` containing the deposited amount, `(err u105)` if amount is zero.

**Access:** Any principal.

---

#### `distribute-funds`

Distributes a proportional share of the funding pool to the owner of the specified project. The admin must call this function. The project must be active, meet the minimum oracle assessment threshold, have a non-zero impact score, and the pool must have sufficient balance.

**Distribution formula:**

```
payout = (project-impact-score / total-impact-score) * funding-pool
```

```clarity
(define-public (distribute-funds (project-id uint)) ...)
```

| Parameter | Type | Description |
|---|---|---|
| `project-id` | `uint` | The ID of the project to receive the distribution |

**Returns:** `(ok uint)` containing the payout amount in micro-STX on success.

| Error | Code | Condition |
|---|---|---|
| `ERR-NOT-AUTHORIZED` | `u100` | Caller is not admin |
| `ERR-PROJECT-NOT-FOUND` | `u101` | Project ID does not exist |
| `ERR-PROJECT-INACTIVE` | `u107` | Project is deactivated |
| `ERR-NOT-ENOUGH-ORACLES` | `u109` | Project has fewer submissions than `min-oracles-required` |
| `ERR-INSUFFICIENT-FUNDS` | `u106` | Pool is empty or calculated payout rounds to zero |
| `ERR-INVALID-INPUT` | `u110` | Global total impact score is zero |
| `ERR-INVALID-SCORE` | `u104` | Project impact score is zero |

**Access:** Admin only.

---

#### `admin-withdraw`

Allows the admin to withdraw any amount from the funding pool directly to the current admin address. Intended for emergency use or protocol wind-down.

```clarity
(define-public (admin-withdraw (amount uint)) ...)
```

| Parameter | Type | Description |
|---|---|---|
| `amount` | `uint` | Amount in micro-STX to withdraw (must be > 0 and <= pool balance) |

**Returns:** `(ok uint)` on success, `(err u100)` if not admin, `(err u105)` if amount is zero, `(err u106)` if amount exceeds pool balance.

**Access:** Admin only.

---

### Read-Only Functions

Read-only functions do not mutate state and can be called for free by any principal, including off-chain indexers.

---

#### `get-project`

Returns the full record for a project, or `none` if the ID does not exist.

```clarity
(define-read-only (get-project (project-id uint))
  (map-get? projects { project-id: project-id }))
```

**Return type:**

```clarity
(optional {
  name:               (string-ascii 64),
  description:        (string-ascii 256),
  owner:              principal,
  impact-score:       uint,   ;; aggregate score * 100
  oracle-submissions: uint,
  score-sum:          uint,
  funding-received:   uint,   ;; cumulative micro-STX distributed
  active:             bool,
  registered-at:      uint    ;; block height
})
```

---

#### `get-oracle`

Returns the oracle registry entry for a given principal, or `none` if not registered.

```clarity
(define-read-only (get-oracle (oracle principal)) ...)
```

**Return type:**

```clarity
(optional {
  authorized:        bool,
  assessments-count: uint,
  added-at:          uint   ;; block height
})
```

---

#### `get-assessment`

Returns the assessment record for a specific oracle-project pair, or `none` if no assessment exists.

```clarity
(define-read-only (get-assessment (oracle principal) (project-id uint)) ...)
```

**Return type:**

```clarity
(optional {
  score:       uint,
  assessed-at: uint   ;; block height
})
```

---

#### `is-authorized-oracle`

Returns `true` if the given principal is a currently authorized oracle, `false` otherwise.

```clarity
(define-read-only (is-authorized-oracle (oracle principal)) ...)
```

**Return type:** `bool`

---

#### `get-owner-project`

Returns `(some { exists: true })` if the given owner registered the specified project, or `none` otherwise. Useful for off-chain enumeration without a full chain scan.

```clarity
(define-read-only (get-owner-project (owner principal) (project-id uint)) ...)
```

---

#### `get-funding-pool`

Returns the current micro-STX balance of the shared funding pool.

```clarity
(define-read-only (get-funding-pool)) ;; returns uint
```

---

#### `get-project-count`

Returns the total number of projects ever registered (monotonically increasing).

```clarity
(define-read-only (get-project-count)) ;; returns uint
```

---

#### `get-oracle-count`

Returns the number of currently authorized oracles.

```clarity
(define-read-only (get-oracle-count)) ;; returns uint
```

---

#### `get-admin`

Returns the principal of the current contract administrator.

```clarity
(define-read-only (get-admin)) ;; returns principal
```

---

#### `get-min-oracles`

Returns the current minimum oracle assessment threshold for distribution eligibility.

```clarity
(define-read-only (get-min-oracles)) ;; returns uint
```

---

#### `get-total-impact-score`

Returns the running sum of all active project impact scores, used as the denominator in distribution calculations.

```clarity
(define-read-only (get-total-impact-score)) ;; returns uint
```

---

#### `calculate-distribution`

Calculates the projected distribution payout for a project given the current pool balance and impact scores. Does not mutate any state. Returns `(ok u0)` if the project has no impact score or the global total is zero.

```clarity
(define-read-only (calculate-distribution (project-id uint)) ...)
```

**Return type:** `(response uint uint)` - `(ok payout)` where payout is in micro-STX, or `(err u101)` if project not found.

---

## Deployment Guide

### Devnet (Local Development)

Clarinet includes a built-in devnet with pre-funded test accounts defined in `settings/Devnet.toml`. The deployer account and wallets 1-8 each have 100 billion STX available for testing.

```bash
cd ClimateChain_contract
clarinet integrate
```

This starts a local Stacks node and deploys the contract automatically based on `Clarinet.toml`. The contract is accessible at:

```
ST1PQHQKV0RJXZFY1DGX8MNSNYVE3VGZJSRTPGZGM.ClimateChain
```

(Address will match the `deployer` account in `Devnet.toml`.)

### Testnet Deployment

1. Ensure you have a funded Stacks testnet wallet. You can obtain testnet STX from the [Stacks faucet](https://explorer.hiro.so/sandbox/faucet?chain=testnet).

2. Configure your deployer account in `settings/Testnet.toml`.

3. Deploy using Clarinet:

```bash
clarinet deployments generate --testnet
clarinet deployments apply --testnet
```

4. Confirm the deployment transaction on the [Stacks Testnet Explorer](https://explorer.hiro.so/?chain=testnet).

### Mainnet Deployment

**Pre-deployment checklist:**

- [ ] All tests pass locally: `npm test`
- [ ] Contract has been audited by a qualified third party
- [ ] Admin key is secured with a hardware wallet or multi-sig setup
- [ ] Initial `min-oracles-required` value reflects governance requirements
- [ ] Oracle principals have been identified and confirmed
- [ ] Emergency withdrawal plan documented

Deploy to mainnet:

```bash
clarinet deployments generate --mainnet
clarinet deployments apply --mainnet
```

Confirm on the [Stacks Mainnet Explorer](https://explorer.hiro.so/).

### Post-Deployment Setup

After deployment, the admin (deployer) should:

1. Authorize the initial set of oracle principals via `authorize-oracle`.
2. Set the desired minimum oracle threshold via `set-min-oracles`.
3. Announce the contract address and oracle registry publicly.
4. (Optional) Transfer the admin role to a governance contract or multi-sig via `set-admin`.

---

## Security Notes

**Centralized Admin Role**
The admin has broad privileges: authorizing/revoking oracles, triggering fund distributions, adjusting the oracle threshold, withdrawing pool funds, and deactivating projects. In production, the admin role should be held by a multi-signature principal or a governance contract rather than a single EOA.

**Oracle Trust Assumptions**
The protocol places significant trust in the authorized oracle set. Colluding oracles can artificially inflate scores for favored projects. Governance should establish clear qualification criteria, publish oracle identities, and maintain the right to revoke oracles without notice. Setting `min-oracles-required` to a sufficiently high value increases the cost of collusion.

**Integer Division Rounding**
Payout calculations use integer division. For projects with very low relative impact scores or extremely small pool sizes, the computed payout may round down to zero, in which case `distribute-funds` returns `ERR-INSUFFICIENT-FUNDS`. Pool deposits should be sized relative to the number of projects to avoid rounding losses.

**Score Precision**
Impact scores are stored as `score-sum * 100 / oracle-count`. The factor of 100 provides fixed-point precision equivalent to two decimal places. This means `impact-score = 8700` represents an average score of 87.00. Callers reading `impact-score` from `get-project` should divide by 100 to display the human-readable value.

**Immutable Assessment Records**
Oracle assessments cannot be modified after submission. There is no mechanism to correct a mistaken score. Oracles should verify project eligibility and their intended score before calling `submit-assessment`.

**No Oracle Incentive Mechanism**
The current protocol does not reward oracles for submitting assessments. Governance or a companion contract should establish off-chain or supplementary on-chain incentives to sustain oracle participation over time.

**Admin Withdrawal Risk**
The `admin-withdraw` function allows the admin to remove any amount from the funding pool at any time, including funds deposited by third parties. This is an intentional escape hatch, but depositors should be aware that funds are not locked against admin withdrawal. Governance controls on the admin role are the primary mitigation.

**No Re-Entrancy Risk**
Clarity's execution model is synchronous and does not support re-entrant calls. STX transfers via `stx-transfer?` are atomic within the transaction. There is no re-entrancy attack surface in this contract.

**Project ID Monotonicity**
Project IDs are assigned sequentially and never reused. A deactivated project retains its ID and historical record permanently on-chain.

**Testnet vs Mainnet Addresses**
Clarity constants like `CONTRACT-OWNER` are bound at deployment time to `tx-sender`. Ensure the deploying key on mainnet matches the intended long-term admin principal before broadcasting the deployment transaction.

---

## License

This project is released under the MIT License. See `LICENSE` for details.
