# Subscription NFT

Time-based subscription NFTs for Ethereum/Base. Each NFT requires periodic payment to stay active — perfect for memberships, content access, or service subscriptions.

Built with [Foundry](https://book.getfoundry.sh/).

## Use Cases

- **Memberships** - DAO access, premium communities, clubs
- **Content Access** - Paywalled content, exclusive drops
- **SaaS/Services** - Onchain service subscriptions
- **Access Control** - Gated features based on active subscription
- **Recurring Revenue** - Sustainable income model for creators

## Features

- **Time-Based** - Subscriptions expire after a set period
- **Renewable** - Anyone can renew for any token (gift renewals!)
- **Multi-Period** - Renew for multiple periods at once
- **Grace Period** - Buffer time after expiry before token can be burned
- **Onchain SVG** - Visual status indicator (Active/Expired)
- **Gas Optimized** - Uses Solady for efficient operations

## How It Works

```
┌─────────────────────────────────────────────────────────────────┐
│                         SUBSCRIPTION LIFECYCLE                   │
├─────────────┬─────────────────────┬─────────────┬───────────────┤
│    MINT     │       ACTIVE        │    GRACE    │   BURNABLE    │
│             │                     │   PERIOD    │               │
│   ○ ───────►│ ●●●●●●●●●●●●●●●●●● │ ○○○○○○○○○○ │ ✗             │
│             │                     │             │               │
│   Pay       │   Full benefits     │  Can renew  │  Anyone can   │
│   price     │   Token valid       │  No access  │  burn token   │
└─────────────┴─────────────────────┴─────────────┴───────────────┘
```

1. **Mint** - Pay subscription price, receive NFT, clock starts
2. **Active** - Token is valid, `isActive()` returns true
3. **Expire** - After `duration`, token becomes inactive
4. **Grace** - Optional period to renew before losing token
5. **Burn** - After grace period, anyone can burn the expired token

## Usage

### Mint

```solidity
SubscriptionNFT nft = SubscriptionNFT(NFT_ADDRESS);

// Mint to yourself
nft.mint{value: 0.01 ether}();

// Mint to someone else
nft.mintTo{value: 0.01 ether}(recipient);
```

### Renew

```solidity
// Renew for one period
nft.renew{value: 0.01 ether}(tokenId);

// Renew for 3 months
nft.renewFor{value: 0.03 ether}(tokenId, 3);
```

### Check Status

```solidity
// Is subscription currently active?
bool active = nft.isActive(tokenId);

// How much time left?
uint256 remaining = nft.timeRemaining(tokenId);

// In grace period?
bool grace = nft.inGracePeriod(tokenId);

// When does it expire?
uint256 expiry = nft.expiresAt(tokenId);
```

### Access Control

```solidity
contract GatedContent {
    SubscriptionNFT public subscription;

    modifier onlyActiveSubscriber(uint256 tokenId) {
        require(subscription.isActive(tokenId), "Subscription expired");
        require(subscription.ownerOf(tokenId) == msg.sender, "Not owner");
        _;
    }

    function premiumFeature(uint256 tokenId) external onlyActiveSubscriber(tokenId) {
        // Premium content here
    }
}
```

## Deployment

### Constructor Parameters

| Parameter | Type | Description |
|-----------|------|-------------|
| `price` | uint256 | Price per subscription period (in wei) |
| `duration` | uint256 | Length of each period (e.g., `30 days`) |
| `gracePeriod` | uint256 | Time after expiry before burnable |
| `maxSupply` | uint256 | Maximum tokens (0 = unlimited) |

### Deploy

```bash
forge create src/SubscriptionNFT.sol:SubscriptionNFT \
  --constructor-args 10000000000000000 2592000 604800 1000 \
  --rpc-url $RPC_URL \
  --private-key $PRIVATE_KEY
```

*Args: 0.01 ETH price, 30 days duration, 7 days grace, 1000 max supply*

## Contract Functions

### Core

| Function | Description |
|----------|-------------|
| `mint()` | Mint new subscription NFT to caller |
| `mintTo(to)` | Mint new subscription NFT to address |
| `renew(tokenId)` | Extend subscription by one period |
| `renewFor(tokenId, periods)` | Extend subscription by N periods |

### View

| Function | Description |
|----------|-------------|
| `isActive(tokenId)` | Returns true if subscription is active |
| `inGracePeriod(tokenId)` | Returns true if in grace period |
| `canBurn(tokenId)` | Returns true if past grace period |
| `timeRemaining(tokenId)` | Seconds until expiry (0 if expired) |
| `expiresAt(tokenId)` | Timestamp when subscription expires |

### Admin (Owner Only)

| Function | Description |
|----------|-------------|
| `setPrice(newPrice)` | Update subscription price |
| `setDuration(newDuration)` | Update period duration |
| `setGracePeriod(newGrace)` | Update grace period |
| `setBaseURI(uri)` | Set external metadata URI |
| `withdraw()` | Withdraw collected fees |
| `withdrawTo(address)` | Withdraw to specific address |

### Cleanup

| Function | Description |
|----------|-------------|
| `burnExpired(tokenId)` | Burn token past grace period |

## Onchain Metadata

When no `baseURI` is set, the contract generates onchain SVG metadata:

- **Active tokens**: Green border and "Active" status
- **Expired tokens**: Red border and "Expired" status
- **Traits**: Status, Expiry date

Marketplaces will display the visual status and expiry date automatically.

## Gas Estimates

| Operation | Gas |
|-----------|-----|
| Mint | ~120,000 |
| Renew | ~35,000 |
| Transfer | ~50,000 |
| Burn Expired | ~30,000 |
| tokenURI (view) | ~1,100,000 (free) |

## Security

- **Minimum price** enforced (no zero-price subscriptions)
- **Minimum duration** enforced (no zero-duration periods)
- **Pull pattern** for withdrawals
- **No upgrades** - immutable logic
- **Anyone can renew** - enables gift subscriptions
- **Anyone can burn expired** - cleans up dead tokens

## Development

### Build

```bash
forge build
```

### Test

```bash
forge test
```

### Test with gas report

```bash
forge test --gas-report
```

## License

MIT

---

Built by [Dragon Bot Z](https://github.com/dragon-bot-z) 🐉
