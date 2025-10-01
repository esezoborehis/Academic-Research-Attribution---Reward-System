;; Academic Research Attribution & Reward System
;; A decentralized platform for managing research papers, citations, and rewarding contributors

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-already-exists (err u103))
(define-constant err-invalid-input (err u104))
(define-constant err-insufficient-funds (err u105))
(define-constant err-already-cited (err u106))
(define-constant err-cannot-cite-self (err u107))
(define-constant err-invalid-contribution (err u108))

;; Data Variables
(define-data-var paper-id-nonce uint u0)
(define-data-var citation-id-nonce uint u0)
(define-data-var review-id-nonce uint u0)
(define-data-var reward-pool uint u0)
(define-data-var citation-reward-amount uint u100) ;; Default reward per citation
(define-data-var review-reward-amount uint u50) ;; Default reward per review

;; Data Maps

;; Research Papers
(define-map papers
    { paper-id: uint }
    {
        author: principal,
        title: (string-ascii 256),
        abstract: (string-ascii 1024),
        ipfs-hash: (string-ascii 128),
        category: (string-ascii 64),
        published-at: uint,
        citation-count: uint,
        total-rewards-earned: uint,
        verified: bool
    }
)

;; Co-authors mapping
(define-map paper-coauthors
    { paper-id: uint, author: principal }
    { contribution-percentage: uint }
)

;; Citations
(define-map citations
    { citation-id: uint }
    {
        citing-paper-id: uint,
        cited-paper-id: uint,
        citation-context: (string-ascii 512),
        cited-at: uint,
        rewarded: bool
    }
)

;; Track if a paper has cited another (prevent duplicates)
(define-map paper-citation-exists
    { citing-paper: uint, cited-paper: uint }
    { exists: bool }
)

;; Peer Reviews
(define-map reviews
    { review-id: uint }
    {
        paper-id: uint,
        reviewer: principal,
        rating: uint, ;; 1-5 scale
        comments: (string-ascii 512),
        reviewed-at: uint,
        rewarded: bool
    }
)

;; Researcher Profiles
(define-map researchers
    { researcher: principal }
    {
        name: (string-ascii 128),
        institution: (string-ascii 128),
        h-index: uint,
        total-papers: uint,
        total-citations: uint,
        total-rewards: uint,
        joined-at: uint
    }
)

;; Paper ownership by author
(define-map author-papers
    { author: principal, paper-id: uint }
    { is-author: bool }
)

;; Read-only functions

(define-read-only (get-paper (paper-id uint))
    (map-get? papers { paper-id: paper-id })
)

(define-read-only (get-citation (citation-id uint))
    (map-get? citations { citation-id: citation-id })
)

(define-read-only (get-review (review-id uint))
    (map-get? reviews { review-id: review-id })
)

(define-read-only (get-researcher (researcher principal))
    (map-get? researchers { researcher: researcher })
)

(define-read-only (get-coauthor-contribution (paper-id uint) (author principal))
    (map-get? paper-coauthors { paper-id: paper-id, author: author })
)

(define-read-only (has-cited (citing-paper uint) (cited-paper uint))
    (default-to false 
        (get exists (map-get? paper-citation-exists 
            { citing-paper: citing-paper, cited-paper: cited-paper }))
    )
)

(define-read-only (get-reward-pool)
    (ok (var-get reward-pool))
)

(define-read-only (get-citation-reward-amount)
    (ok (var-get citation-reward-amount))
)

(define-read-only (get-review-reward-amount)
    (ok (var-get review-reward-amount))
)

(define-read-only (is-paper-author (paper-id uint) (author principal))
    (default-to false
        (get is-author (map-get? author-papers { author: author, paper-id: paper-id }))
    )
)

;; Private functions

(define-private (update-researcher-stats (researcher principal) (papers-delta int) (citations-delta int))
    (let
        (
            (current-profile (default-to
                {
                    name: "",
                    institution: "",
                    h-index: u0,
                    total-papers: u0,
                    total-citations: u0,
                    total-rewards: u0,
                    joined-at: u0
                }
                (map-get? researchers { researcher: researcher })
            ))
        )
        (map-set researchers
            { researcher: researcher }
            (merge current-profile {
                total-papers: (if (>= papers-delta 0)
                    (+ (get total-papers current-profile) (to-uint papers-delta))
                    (get total-papers current-profile)),
                total-citations: (if (>= citations-delta 0)
                    (+ (get total-citations current-profile) (to-uint citations-delta))
                    (get total-citations current-profile))
            })
        )
    )
)

;; Public functions

;; Register or update researcher profile
(define-public (register-researcher (name (string-ascii 128)) (institution (string-ascii 128)))
    (let
        (
            (existing-profile (map-get? researchers { researcher: tx-sender }))
        )
        (if (is-none existing-profile)
            (ok (map-set researchers
                { researcher: tx-sender }
                {
                    name: name,
                    institution: institution,
                    h-index: u0,
                    total-papers: u0,
                    total-citations: u0,
                    total-rewards: u0,
                    joined-at: stacks-block-height
                }
            ))
            (ok (map-set researchers
                { researcher: tx-sender }
                (merge (unwrap-panic existing-profile) {
                    name: name,
                    institution: institution
                })
            ))
        )
    )
)

;; Submit a research paper
(define-public (submit-paper 
    (title (string-ascii 256))
    (abstract (string-ascii 1024))
    (ipfs-hash (string-ascii 128))
    (category (string-ascii 64))
)
    (let
        (
            (new-paper-id (+ (var-get paper-id-nonce) u1))
        )
        (asserts! (> (len title) u0) err-invalid-input)
        (asserts! (> (len ipfs-hash) u0) err-invalid-input)
        
        ;; Create paper
        (map-set papers
            { paper-id: new-paper-id }
            {
                author: tx-sender,
                title: title,
                abstract: abstract,
                ipfs-hash: ipfs-hash,
                category: category,
                published-at: stacks-block-height,
                citation-count: u0,
                total-rewards-earned: u0,
                verified: false
            }
        )
        
        ;; Set author ownership
        (map-set author-papers
            { author: tx-sender, paper-id: new-paper-id }
            { is-author: true }
        )
        
        ;; Update researcher stats
        (update-researcher-stats tx-sender 1 0)
        
        ;; Increment nonce
        (var-set paper-id-nonce new-paper-id)
        (ok new-paper-id)
    )
)

;; Add co-author to a paper
(define-public (add-coauthor (paper-id uint) (coauthor principal) (contribution-pct uint))
    (let
        (
            (paper (unwrap! (map-get? papers { paper-id: paper-id }) err-not-found))
        )
        (asserts! (is-eq tx-sender (get author paper)) err-unauthorized)
        (asserts! (<= contribution-pct u100) err-invalid-contribution)
        (asserts! (not (is-eq coauthor tx-sender)) err-invalid-input)
        
        (map-set paper-coauthors
            { paper-id: paper-id, author: coauthor }
            { contribution-percentage: contribution-pct }
        )
        
        (map-set author-papers
            { author: coauthor, paper-id: paper-id }
            { is-author: true }
        )
        
        (ok true)
    )
)

;; Cite a paper
(define-public (cite-paper 
    (citing-paper-id uint)
    (cited-paper-id uint)
    (citation-context (string-ascii 512))
)
    (let
        (
            (citing-paper (unwrap! (map-get? papers { paper-id: citing-paper-id }) err-not-found))
            (cited-paper (unwrap! (map-get? papers { paper-id: cited-paper-id }) err-not-found))
            (new-citation-id (+ (var-get citation-id-nonce) u1))
        )
        ;; Validations
        (asserts! (is-eq tx-sender (get author citing-paper)) err-unauthorized)
        (asserts! (not (is-eq citing-paper-id cited-paper-id)) err-cannot-cite-self)
        (asserts! (not (has-cited citing-paper-id cited-paper-id)) err-already-cited)
        
        ;; Create citation record
        (map-set citations
            { citation-id: new-citation-id }
            {
                citing-paper-id: citing-paper-id,
                cited-paper-id: cited-paper-id,
                citation-context: citation-context,
                cited-at: stacks-block-height,
                rewarded: false
            }
        )
        
        ;; Mark citation exists
        (map-set paper-citation-exists
            { citing-paper: citing-paper-id, cited-paper: cited-paper-id }
            { exists: true }
        )
        
        ;; Update cited paper citation count
        (map-set papers
            { paper-id: cited-paper-id }
            (merge cited-paper {
                citation-count: (+ (get citation-count cited-paper) u1)
            })
        )
        
        ;; Update cited author stats
        (update-researcher-stats (get author cited-paper) 0 1)
        
        ;; Increment nonce
        (var-set citation-id-nonce new-citation-id)
        (ok new-citation-id)
    )
)

;; Submit peer review
(define-public (submit-review
    (paper-id uint)
    (rating uint)
    (comments (string-ascii 512))
)
    (let
        (
            (paper (unwrap! (map-get? papers { paper-id: paper-id }) err-not-found))
            (new-review-id (+ (var-get review-id-nonce) u1))
        )
        (asserts! (and (>= rating u1) (<= rating u5)) err-invalid-input)
        (asserts! (not (is-eq tx-sender (get author paper))) err-unauthorized)
        
        (map-set reviews
            { review-id: new-review-id }
            {
                paper-id: paper-id,
                reviewer: tx-sender,
                rating: rating,
                comments: comments,
                reviewed-at: stacks-block-height,
                rewarded: false
            }
        )
        
        (var-set review-id-nonce new-review-id)
        (ok new-review-id)
    )
)

;; Fund reward pool (anyone can contribute)
(define-public (fund-reward-pool (amount uint))
    (begin
        (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
        (var-set reward-pool (+ (var-get reward-pool) amount))
        (ok true)
    )
)

;; Distribute citation reward
(define-public (distribute-citation-reward (citation-id uint))
    (let
        (
            (citation (unwrap! (map-get? citations { citation-id: citation-id }) err-not-found))
            (cited-paper (unwrap! (map-get? papers { paper-id: (get cited-paper-id citation) }) err-not-found))
            (reward-amount (var-get citation-reward-amount))
            (current-pool (var-get reward-pool))
        )
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (asserts! (not (get rewarded citation)) err-already-exists)
        (asserts! (>= current-pool reward-amount) err-insufficient-funds)
        
        ;; Transfer reward to cited paper author
        (try! (as-contract (stx-transfer? reward-amount tx-sender (get author cited-paper))))
        
        ;; Update citation as rewarded
        (map-set citations
            { citation-id: citation-id }
            (merge citation { rewarded: true })
        )
        
        ;; Update paper rewards
        (map-set papers
            { paper-id: (get cited-paper-id citation) }
            (merge cited-paper {
                total-rewards-earned: (+ (get total-rewards-earned cited-paper) reward-amount)
            })
        )
        
        ;; Update researcher rewards
        (let
            (
                (researcher (unwrap! (map-get? researchers { researcher: (get author cited-paper) }) err-not-found))
            )
            (map-set researchers
                { researcher: (get author cited-paper) }
                (merge researcher {
                    total-rewards: (+ (get total-rewards researcher) reward-amount)
                })
            )
        )
        
        ;; Update pool
        (var-set reward-pool (- current-pool reward-amount))
        (ok true)
    )
)

;; Distribute review reward
(define-public (distribute-review-reward (review-id uint))
    (let
        (
            (review (unwrap! (map-get? reviews { review-id: review-id }) err-not-found))
            (reward-amount (var-get review-reward-amount))
            (current-pool (var-get reward-pool))
        )
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (asserts! (not (get rewarded review)) err-already-exists)
        (asserts! (>= current-pool reward-amount) err-insufficient-funds)
        
        ;; Transfer reward to reviewer
        (try! (as-contract (stx-transfer? reward-amount tx-sender (get reviewer review))))
        
        ;; Update review as rewarded
        (map-set reviews
            { review-id: review-id }
            (merge review { rewarded: true })
        )
        
        ;; Update reviewer rewards
        (let
            (
                (researcher (unwrap! (map-get? researchers { researcher: (get reviewer review) }) err-not-found))
            )
            (map-set researchers
                { researcher: (get reviewer review) }
                (merge researcher {
                    total-rewards: (+ (get total-rewards researcher) reward-amount)
                })
            )
        )
        
        ;; Update pool
        (var-set reward-pool (- current-pool reward-amount))
        (ok true)
    )
)

;; Verify paper (owner only)
(define-public (verify-paper (paper-id uint))
    (let
        (
            (paper (unwrap! (map-get? papers { paper-id: paper-id }) err-not-found))
        )
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        
        (map-set papers
            { paper-id: paper-id }
            (merge paper { verified: true })
        )
        (ok true)
    )
)

;; Update reward amounts (owner only)
(define-public (set-citation-reward (amount uint))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (var-set citation-reward-amount amount)
        (ok true)
    )
)

(define-public (set-review-reward (amount uint))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (var-set review-reward-amount amount)
        (ok true)
    )
)