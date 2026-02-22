;; title: ClimateChain
;; version: 1.0.0
;; summary: Climate project prioritization protocol with on-chain impact assessment oracles and transparent fund distribution
;; description:
;;   Enables registration of climate projects, oracle-based impact scoring,
;;   score aggregation, and proportional STX fund distribution to project owners.
;;   Admins manage the oracle registry and trigger distributions; oracles submit
;;   per-project impact scores (1-100); fund allocation is proportional to each
;;   project's aggregated impact score relative to the global total.

;; ============================================================
;; CONSTANTS
;; ============================================================

(define-constant CONTRACT-OWNER tx-sender)

;; Error codes
(define-constant ERR-NOT-AUTHORIZED       (err u100))
(define-constant ERR-PROJECT-NOT-FOUND    (err u101))
(define-constant ERR-ORACLE-NOT-FOUND     (err u102))
(define-constant ERR-ALREADY-EXISTS       (err u103))
(define-constant ERR-INVALID-SCORE        (err u104))
(define-constant ERR-INVALID-AMOUNT       (err u105))
(define-constant ERR-INSUFFICIENT-FUNDS   (err u106))
(define-constant ERR-PROJECT-INACTIVE     (err u107))
(define-constant ERR-ALREADY-ASSESSED     (err u108))
(define-constant ERR-NOT-ENOUGH-ORACLES   (err u109))
(define-constant ERR-INVALID-INPUT        (err u110))

;; Score bounds (inclusive)
(define-constant MIN-SCORE u1)
(define-constant MAX-SCORE u100)

;; ============================================================
;; DATA VARS
;; ============================================================

;; Current contract administrator
(define-data-var admin principal CONTRACT-OWNER)

;; Monotonically increasing project ID counter
(define-data-var project-count uint u0)

;; Number of currently authorized oracles
(define-data-var oracle-count uint u0)

;; Total STX (in micro-STX) held in the funding pool
(define-data-var funding-pool uint u0)

;; Minimum number of oracle assessments a project must have before
;; it is eligible for fund distribution
(define-data-var min-oracles-required uint u1)

;; Running sum of all active project impact scores, used for
;; proportional distribution calculations
(define-data-var total-impact-score uint u0)

;; ============================================================
;; DATA MAPS
;; ============================================================

;; Core project registry
;; impact-score is stored as (score-sum * 100 / oracle-submissions) for
;; fixed-point precision without floats
(define-map projects
  { project-id: uint }
  {
    name:               (string-ascii 64),
    description:        (string-ascii 256),
    owner:              principal,
    impact-score:       uint,   ;; aggregate score * 100 for precision
    oracle-submissions: uint,   ;; total oracle votes received
    score-sum:          uint,   ;; running sum of raw oracle scores
    funding-received:   uint,   ;; cumulative micro-STX distributed
    active:             bool,
    registered-at:      uint    ;; block height at registration
  }
)

;; Oracle registry
(define-map oracles
  { oracle: principal }
  {
    authorized:        bool,
    assessments-count: uint,
    added-at:          uint
  }
)

;; Immutable per-oracle-per-project assessment records
(define-map oracle-assessments
  { oracle: principal, project-id: uint }
  {
    score:       uint,
    assessed-at: uint
  }
)

;; Reverse index: owner -> project-id (supports off-chain enumeration)
(define-map project-owner-index
  { owner: principal, project-id: uint }
  { exists: bool }
)

;; ============================================================
;; PRIVATE HELPERS
;; ============================================================

(define-private (is-admin)
  (is-eq tx-sender (var-get admin))
)

(define-private (is-authorized-oracle-internal (caller principal))
  (match (map-get? oracles { oracle: caller })
    oracle-data (get authorized oracle-data)
    false
  )
)

;; ============================================================
;; PUBLIC FUNCTIONS - ADMIN
;; ============================================================

;; Transfer the admin role to a new principal
(define-public (set-admin (new-admin principal))
  (begin
    (asserts! (is-admin) ERR-NOT-AUTHORIZED)
    (var-set admin new-admin)
    (ok new-admin)
  )
)

;; Set the minimum number of oracle assessments required before a
;; project may receive a distribution
(define-public (set-min-oracles (min-count uint))
  (begin
    (asserts! (is-admin) ERR-NOT-AUTHORIZED)
    (asserts! (> min-count u0) ERR-INVALID-INPUT)
    (var-set min-oracles-required min-count)
    (ok min-count)
  )
)

;; Add a new authorized oracle; fails if the principal is already registered
(define-public (authorize-oracle (oracle principal))
  (begin
    (asserts! (is-admin) ERR-NOT-AUTHORIZED)
    (asserts! (is-none (map-get? oracles { oracle: oracle })) ERR-ALREADY-EXISTS)
    (map-set oracles
      { oracle: oracle }
      {
        authorized:        true,
        assessments-count: u0,
        added-at:          stacks-block-height
      }
    )
    (var-set oracle-count (+ (var-get oracle-count) u1))
    (ok oracle)
  )
)

;; Revoke an oracle's authorization (record is kept, authorized flag cleared)
(define-public (revoke-oracle (oracle principal))
  (let
    (
      (oracle-data (unwrap! (map-get? oracles { oracle: oracle }) ERR-ORACLE-NOT-FOUND))
    )
    (asserts! (is-admin) ERR-NOT-AUTHORIZED)
    (asserts! (get authorized oracle-data) ERR-NOT-AUTHORIZED)
    (map-set oracles
      { oracle: oracle }
      (merge oracle-data { authorized: false })
    )
    (var-set oracle-count (- (var-get oracle-count) u1))
    (ok oracle)
  )
)

;; ============================================================
;; PUBLIC FUNCTIONS - PROJECTS
;; ============================================================

;; Register a new climate project; returns the assigned project ID
(define-public (register-project
    (name        (string-ascii 64))
    (description (string-ascii 256)))
  (let
    (
      (new-id (+ (var-get project-count) u1))
    )
    (asserts! (> (len name) u0)        ERR-INVALID-INPUT)
    (asserts! (> (len description) u0) ERR-INVALID-INPUT)
    (map-set projects
      { project-id: new-id }
      {
        name:               name,
        description:        description,
        owner:              tx-sender,
        impact-score:       u0,
        oracle-submissions: u0,
        score-sum:          u0,
        funding-received:   u0,
        active:             true,
        registered-at:      stacks-block-height
      }
    )
    (map-set project-owner-index
      { owner: tx-sender, project-id: new-id }
      { exists: true }
    )
    (var-set project-count new-id)
    (ok new-id)
  )
)

;; Toggle a project's active status (callable by the project owner or admin)
(define-public (set-project-status (project-id uint) (active bool))
  (let
    (
      (project (unwrap! (map-get? projects { project-id: project-id }) ERR-PROJECT-NOT-FOUND))
    )
    (asserts! (or (is-eq tx-sender (get owner project)) (is-admin)) ERR-NOT-AUTHORIZED)
    (map-set projects
      { project-id: project-id }
      (merge project { active: active })
    )
    (ok active)
  )
)

;; ============================================================
;; PUBLIC FUNCTIONS - ORACLE ASSESSMENT
;; ============================================================

;; Submit an impact score (1-100) for a project.
;; Each oracle may assess a given project exactly once.
;; The project's aggregate impact-score is recalculated on every submission.
(define-public (submit-assessment (project-id uint) (score uint))
  (let
    (
      (project     (unwrap! (map-get? projects     { project-id: project-id })          ERR-PROJECT-NOT-FOUND))
      (oracle-data (unwrap! (map-get? oracles      { oracle: tx-sender })               ERR-NOT-AUTHORIZED))
    )
    (asserts! (get authorized oracle-data)                                               ERR-NOT-AUTHORIZED)
    (asserts! (get active project)                                                       ERR-PROJECT-INACTIVE)
    (asserts! (and (>= score MIN-SCORE) (<= score MAX-SCORE))                           ERR-INVALID-SCORE)
    (asserts! (is-none (map-get? oracle-assessments { oracle: tx-sender, project-id: project-id }))
                                                                                         ERR-ALREADY-ASSESSED)
    ;; Persist the individual assessment
    (map-set oracle-assessments
      { oracle: tx-sender, project-id: project-id }
      { score: score, assessed-at: stacks-block-height }
    )
    ;; Increment oracle assessment counter
    (map-set oracles
      { oracle: tx-sender }
      (merge oracle-data { assessments-count: (+ (get assessments-count oracle-data) u1) })
    )
    ;; Recalculate aggregate project score and update global tracker
    (let
      (
        (new-sum   (+ (get score-sum project) score))
        (new-count (+ (get oracle-submissions project) u1))
        (new-score (/ (* new-sum u100) new-count))
        (old-score (get impact-score project))
      )
      (var-set total-impact-score
        (+ (- (var-get total-impact-score) old-score) new-score)
      )
      (map-set projects
        { project-id: project-id }
        (merge project
          {
            score-sum:          new-sum,
            oracle-submissions: new-count,
            impact-score:       new-score
          }
        )
      )
    )
    (ok score)
  )
)

;; ============================================================
;; PUBLIC FUNCTIONS - FUNDING
;; ============================================================

;; Deposit micro-STX into the shared funding pool
(define-public (deposit-funds (amount uint))
  (begin
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
    (var-set funding-pool (+ (var-get funding-pool) amount))
    (ok amount)
  )
)

;; Distribute funds to a specific project proportional to its impact score.
;; Distribution = (project-impact-score / total-impact-score) * funding-pool
;; Only the admin may trigger distributions; projects must meet the minimum
;; oracle assessment threshold.
(define-public (distribute-funds (project-id uint))
  (let
    (
      (project      (unwrap! (map-get? projects { project-id: project-id }) ERR-PROJECT-NOT-FOUND))
      (pool         (var-get funding-pool))
      (total-score  (var-get total-impact-score))
      (proj-score   (get impact-score project))
    )
    (asserts! (is-admin)                                                        ERR-NOT-AUTHORIZED)
    (asserts! (get active project)                                              ERR-PROJECT-INACTIVE)
    (asserts! (>= (get oracle-submissions project) (var-get min-oracles-required))
                                                                                ERR-NOT-ENOUGH-ORACLES)
    (asserts! (> pool u0)                                                       ERR-INSUFFICIENT-FUNDS)
    (asserts! (> total-score u0)                                                ERR-INVALID-INPUT)
    (asserts! (> proj-score u0)                                                 ERR-INVALID-SCORE)
    (let
      (
        (payout       (/ (* proj-score pool) total-score))
        (proj-owner   (get owner project))
      )
      (asserts! (> payout u0) ERR-INSUFFICIENT-FUNDS)
      (try! (as-contract (stx-transfer? payout tx-sender proj-owner)))
      (var-set funding-pool (- pool payout))
      (map-set projects
        { project-id: project-id }
        (merge project { funding-received: (+ (get funding-received project) payout) })
      )
      (ok payout)
    )
  )
)

;; Emergency admin withdrawal of remaining pool funds
(define-public (admin-withdraw (amount uint))
  (begin
    (asserts! (is-admin) ERR-NOT-AUTHORIZED)
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    (asserts! (<= amount (var-get funding-pool)) ERR-INSUFFICIENT-FUNDS)
    (try! (as-contract (stx-transfer? amount tx-sender (var-get admin))))
    (var-set funding-pool (- (var-get funding-pool) amount))
    (ok amount)
  )
)

;; ============================================================
;; READ-ONLY FUNCTIONS
;; ============================================================

;; Retrieve full project details by ID
(define-read-only (get-project (project-id uint))
  (map-get? projects { project-id: project-id })
)

;; Retrieve oracle registry entry
(define-read-only (get-oracle (oracle principal))
  (map-get? oracles { oracle: oracle })
)

;; Retrieve a specific oracle's assessment for a project
(define-read-only (get-assessment (oracle principal) (project-id uint))
  (map-get? oracle-assessments { oracle: oracle, project-id: project-id })
)

;; Check whether a principal is currently an authorized oracle
(define-read-only (is-authorized-oracle (oracle principal))
  (is-authorized-oracle-internal oracle)
)

;; Check whether a given owner registered a specific project
(define-read-only (get-owner-project (owner principal) (project-id uint))
  (map-get? project-owner-index { owner: owner, project-id: project-id })
)

;; Current micro-STX balance of the funding pool
(define-read-only (get-funding-pool)
  (var-get funding-pool)
)

;; Total number of registered projects
(define-read-only (get-project-count)
  (var-get project-count)
)

;; Number of currently authorized oracles
(define-read-only (get-oracle-count)
  (var-get oracle-count)
)

;; Current contract administrator
(define-read-only (get-admin)
  (var-get admin)
)

;; Minimum oracle assessments required for distribution eligibility
(define-read-only (get-min-oracles)
  (var-get min-oracles-required)
)

;; Sum of all active project impact scores
(define-read-only (get-total-impact-score)
  (var-get total-impact-score)
)

;; Calculate the projected distribution payout for a project given the
;; current pool size and score distribution (does not mutate state)
(define-read-only (calculate-distribution (project-id uint))
  (match (map-get? projects { project-id: project-id })
    project
    (let
      (
        (pool        (var-get funding-pool))
        (total-score (var-get total-impact-score))
        (proj-score  (get impact-score project))
      )
      (if (and (> total-score u0) (> proj-score u0))
        (ok (/ (* proj-score pool) total-score))
        (ok u0)
      )
    )
    ERR-PROJECT-NOT-FOUND
  )
)
