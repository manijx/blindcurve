// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @title BlindCurve — blind batch-auction launch window for memecoins on BNB Chain
/// @notice Bonding-curve launches are sniped in the first blocks: bots see every
///         buy, front-run the curve, and dump on retail. BlindCurve replaces the
///         first-come-first-served opening with a short commit–reveal batch auction:
///         bids (price + quantity) stay hidden during the commit window, everyone
///         who wins pays the same uniform clearing price, per-wallet caps bound
///         whale/sniper share, and only then does the public curve open.
/// @dev Privacy model (honest): during commit, observers see a wallet, a hash and
///      an escrow deposit rounded up to a fixed bucket. They do NOT see the bid
///      price, the quantity, or the exact spend. After reveal, bids are public —
///      the privacy is temporal (no sniping / copy-trading during price discovery),
///      not permanent anonymity. Rules are fully verifiable on-chain.

interface IERC20Minimal {
    function transfer(address to, uint256 amount) external returns (bool);
    function transferFrom(address from, address to, uint256 amount) external returns (bool);
    function balanceOf(address account) external view returns (uint256);
}

/// @notice Minimal demo token (whole units, 0 decimals) for local/testnet demos.
contract DemoMemeToken {
    string public name = "BlindCurve Demo Meme";
    string public symbol = "BCDM";
    uint8 public decimals = 0;
    uint256 public totalSupply;
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;
    event Transfer(address indexed from, address indexed to, uint256 amount);
    event Approval(address indexed owner, address indexed spender, uint256 amount);

    constructor(uint256 supply) {
        totalSupply = supply;
        balanceOf[msg.sender] = supply;
        emit Transfer(address(0), msg.sender, supply);
    }

    function approve(address spender, uint256 amount) external returns (bool) {
        allowance[msg.sender][spender] = amount;
        emit Approval(msg.sender, spender, amount);
        return true;
    }

    function transfer(address to, uint256 amount) external returns (bool) {
        _move(msg.sender, to, amount);
        return true;
    }

    function transferFrom(address from, address to, uint256 amount) external returns (bool) {
        uint256 allowed = allowance[from][msg.sender];
        require(allowed >= amount, "allowance");
        if (allowed != type(uint256).max) allowance[from][msg.sender] = allowed - amount;
        _move(from, to, amount);
        return true;
    }

    function _move(address from, address to, uint256 amount) internal {
        require(to != address(0), "zero to");
        require(balanceOf[from] >= amount, "balance");
        balanceOf[from] -= amount;
        balanceOf[to] += amount;
        emit Transfer(from, to, amount);
    }
}

contract BlindCurve {
    uint256 public constant MAX_BIDDERS = 256;
    uint256 public constant NON_REVEAL_PENALTY_BPS = 1_000; // 10% of escrow
    uint256 public constant BPS = 10_000;

    address public immutable creator;
    IERC20Minimal public immutable token;
    uint256 public immutable supply; // token units for sale in the blind window
    uint256 public immutable reservePrice; // wei per token unit, minimum clearing price
    uint256 public immutable maxQtyPerWallet; // anti-whale / anti-sniper cap
    uint256 public immutable bucketWei; // escrow deposits must be a multiple of this
    uint256 public immutable commitEnd;
    uint256 public immutable revealEnd;

    struct Bid {
        bytes32 commitment;
        uint256 escrow;
        uint256 qty; // revealed
        uint256 price; // revealed, wei per unit
        uint256 allocation;
        bool revealed;
        bool claimed;
    }

    mapping(address => Bid) public bids;
    address[] public bidders;

    bool public funded;
    bool public settled;
    uint256 public clearingPrice;
    uint256 public totalAllocated;
    uint256 public creatorProceeds; // wei claimable by creator (incl. penalties)
    bool public creatorClaimed;
    uint256 private _lock = 1;

    event Committed(address indexed bidder, uint256 escrowBucket);
    event Revealed(address indexed bidder, uint256 qty, uint256 price);
    event Settled(uint256 clearingPrice, uint256 totalAllocated, uint256 revealedBids);
    event Claimed(address indexed bidder, uint256 tokens, uint256 refundWei);
    event CreatorClaimed(uint256 proceedsWei, uint256 unsoldTokens);

    modifier nonReentrant() {
        require(_lock == 1, "reentrant");
        _lock = 2;
        _;
        _lock = 1;
    }

    /// @param creator_ Launch creator (receives proceeds + unsold tokens).
    /// @param token_ ERC20 of which the creator escrows `supply_` units via fund().
    constructor(
        address creator_,
        address token_,
        uint256 supply_,
        uint256 reservePrice_,
        uint256 maxQtyPerWallet_,
        uint256 bucketWei_,
        uint256 commitDuration,
        uint256 revealDuration
    ) {
        require(creator_ != address(0) && token_ != address(0) && supply_ > 0, "bad creator/token/supply");
        require(reservePrice_ > 0 && maxQtyPerWallet_ > 0 && maxQtyPerWallet_ <= supply_, "bad params");
        require(bucketWei_ > 0 && commitDuration > 0 && revealDuration > 0, "bad timing/bucket");
        creator = creator_;
        token = IERC20Minimal(token_);
        supply = supply_;
        reservePrice = reservePrice_;
        maxQtyPerWallet = maxQtyPerWallet_;
        bucketWei = bucketWei_;
        commitEnd = block.timestamp + commitDuration;
        revealEnd = commitEnd + revealDuration;
    }

    /// @notice Creator escrows the sale supply. Commits open only after funding,
    ///         so bidders never escrow against an unfunded launch.
    function fund() external {
        require(msg.sender == creator, "only creator");
        require(!funded, "already funded");
        funded = true;
        require(token.transferFrom(msg.sender, address(this), supply), "token escrow failed");
    }

    /// @notice Commitment binds bidder + contract, so a copied hash cannot be
    ///         revealed by anyone else or replayed into another launch.
    function commitmentFor(address bidder, uint256 qty, uint256 price, bytes32 salt)
        public
        view
        returns (bytes32)
    {
        return keccak256(abi.encode(address(this), bidder, qty, price, salt));
    }

    /// @notice Commit a hidden bid. `msg.value` is escrow, rounded up by the
    ///         bidder to a multiple of `bucketWei` so the exact spend is hidden
    ///         inside the bucket. Escrow must cover qty*price at reveal time.
    function commit(bytes32 commitment) external payable {
        require(funded, "launch not funded");
        require(block.timestamp < commitEnd, "commit closed");
        require(msg.sender != creator, "creator cannot bid");
        require(commitment != bytes32(0), "empty commitment");
        require(bids[msg.sender].commitment == bytes32(0), "one bid per wallet");
        require(bidders.length < MAX_BIDDERS, "bidder cap");
        require(msg.value > 0 && msg.value % bucketWei == 0, "escrow must be bucket multiple");
        bids[msg.sender] = Bid(commitment, msg.value, 0, 0, 0, false, false);
        bidders.push(msg.sender);
        emit Committed(msg.sender, msg.value);
    }

    function reveal(uint256 qty, uint256 price, bytes32 salt) external {
        require(block.timestamp >= commitEnd && block.timestamp < revealEnd, "reveal closed");
        Bid storage bid = bids[msg.sender];
        require(bid.commitment != bytes32(0), "no bid");
        require(!bid.revealed, "already revealed");
        require(qty > 0 && qty <= maxQtyPerWallet, "qty over cap");
        require(price >= reservePrice, "below reserve");
        require(bid.escrow >= qty * price, "escrow below bid value");
        require(commitmentFor(msg.sender, qty, price, salt) == bid.commitment, "bad reveal");
        bid.qty = qty;
        bid.price = price;
        bid.revealed = true;
        emit Revealed(msg.sender, qty, price);
    }

    /// @notice Uniform-price settlement. Bids above the clearing price fill in
    ///         full; bids at the clearing price share the remainder pro-rata
    ///         (largest-remainder dust, deterministic). If demand is below
    ///         supply, clearing price is the reserve price and all revealed
    ///         bids fill. Unrevealed bids lose NON_REVEAL_PENALTY_BPS of escrow
    ///         (kills the free option to grief / withhold), rest is refundable.
    function settle() external {
        require(block.timestamp >= revealEnd, "too early");
        require(!settled, "already settled");
        settled = true;

        // Collect revealed bidders.
        address[] memory revealed = new address[](bidders.length);
        uint256 n;
        uint256 totalDemand;
        for (uint256 i = 0; i < bidders.length; i++) {
            Bid storage bid = bids[bidders[i]];
            if (bid.revealed) {
                revealed[n++] = bidders[i];
                totalDemand += bid.qty;
            } else {
                creatorProceeds += (bid.escrow * NON_REVEAL_PENALTY_BPS) / BPS;
            }
        }

        if (n == 0) {
            clearingPrice = reservePrice;
            emit Settled(clearingPrice, 0, 0);
            return;
        }

        // Insertion sort revealed bidders by price desc (n <= 256, settle is once).
        for (uint256 i = 1; i < n; i++) {
            address key = revealed[i];
            uint256 keyPrice = bids[key].price;
            uint256 j = i;
            while (j > 0 && bids[revealed[j - 1]].price < keyPrice) {
                revealed[j] = revealed[j - 1];
                j--;
            }
            revealed[j] = key;
        }

        if (totalDemand <= supply) {
            clearingPrice = reservePrice;
            for (uint256 i = 0; i < n; i++) {
                bids[revealed[i]].allocation = bids[revealed[i]].qty;
                totalAllocated += bids[revealed[i]].qty;
            }
        } else {
            // Find marginal (clearing) price.
            uint256 cumulative;
            uint256 marginalPrice = reservePrice;
            for (uint256 i = 0; i < n; i++) {
                cumulative += bids[revealed[i]].qty;
                if (cumulative >= supply) {
                    marginalPrice = bids[revealed[i]].price;
                    break;
                }
            }
            clearingPrice = marginalPrice;

            uint256 filledAbove;
            uint256 marginalDemand;
            for (uint256 i = 0; i < n; i++) {
                Bid storage bid = bids[revealed[i]];
                if (bid.price > marginalPrice) {
                    bid.allocation = bid.qty;
                    filledAbove += bid.qty;
                } else if (bid.price == marginalPrice) {
                    marginalDemand += bid.qty;
                }
            }
            uint256 remaining = supply - filledAbove;
            // Pro-rata floor for marginal bids, then largest-remainder dust.
            uint256 distributed;
            for (uint256 i = 0; i < n; i++) {
                Bid storage bid = bids[revealed[i]];
                if (bid.price == marginalPrice) {
                    bid.allocation = (remaining * bid.qty) / marginalDemand;
                    distributed += bid.allocation;
                }
            }
            uint256 dust = remaining - distributed;
            // Largest-remainder dust: at most one extra unit per marginal bidder
            // (allocation <= floor), so dust < number of marginal bidders.
            while (dust > 0) {
                address best;
                uint256 bestRemainder;
                for (uint256 i = 0; i < n; i++) {
                    Bid storage bid = bids[revealed[i]];
                    if (bid.price != marginalPrice) continue;
                    if (!_dustEligible(revealed[i], remaining, marginalDemand)) continue;
                    uint256 remainder = (remaining * bid.qty) % marginalDemand;
                    if (best == address(0) || remainder > bestRemainder) {
                        best = revealed[i];
                        bestRemainder = remainder;
                    }
                }
                if (best == address(0)) break;
                bids[best].allocation += 1;
                dust--;
            }
            totalAllocated = supply;
        }

        creatorProceeds += totalAllocated * clearingPrice;
        emit Settled(clearingPrice, totalAllocated, n);
    }

    function _dustEligible(address bidder, uint256 remaining, uint256 marginalDemand) internal view returns (bool) {
        Bid storage bid = bids[bidder];
        uint256 floorAlloc = (remaining * bid.qty) / marginalDemand;
        return bid.allocation <= floorAlloc && bid.allocation < bid.qty;
    }

    /// @notice Claim tokens + refund (revealed), or escrow minus penalty (unrevealed).
    function claim() external nonReentrant {
        require(settled, "not settled");
        Bid storage bid = bids[msg.sender];
        require(bid.commitment != bytes32(0), "no bid");
        require(!bid.claimed, "already claimed");
        bid.claimed = true;

        uint256 refund;
        uint256 tokens;
        if (bid.revealed) {
            tokens = bid.allocation;
            refund = bid.escrow - tokens * clearingPrice;
        } else {
            refund = bid.escrow - (bid.escrow * NON_REVEAL_PENALTY_BPS) / BPS;
        }
        if (tokens > 0) require(token.transfer(msg.sender, tokens), "token transfer failed");
        if (refund > 0) {
            (bool ok,) = msg.sender.call{value: refund}("");
            require(ok, "refund failed");
        }
        emit Claimed(msg.sender, tokens, refund);
    }

    /// @notice Creator collects proceeds (incl. non-reveal penalties) + unsold tokens.
    function creatorClaim() external nonReentrant {
        require(msg.sender == creator, "only creator");
        require(settled, "not settled");
        require(!creatorClaimed, "already claimed");
        creatorClaimed = true;
        uint256 unsold = supply - totalAllocated;
        uint256 proceeds = creatorProceeds;
        creatorProceeds = 0;
        if (unsold > 0) require(token.transfer(creator, unsold), "unsold transfer failed");
        if (proceeds > 0) {
            (bool ok,) = creator.call{value: proceeds}("");
            require(ok, "proceeds failed");
        }
        emit CreatorClaimed(proceeds, unsold);
    }

    function bidderCount() external view returns (uint256) {
        return bidders.length;
    }

    function phase() external view returns (string memory) {
        if (settled) return "settled";
        if (block.timestamp < commitEnd) return "commit";
        if (block.timestamp < revealEnd) return "reveal";
        return "awaiting-settle";
    }
}
