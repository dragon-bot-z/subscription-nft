// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {ERC721} from "solady/tokens/ERC721.sol";
import {Ownable} from "solady/auth/Ownable.sol";
import {SafeTransferLib} from "solady/utils/SafeTransferLib.sol";
import {LibString} from "solady/utils/LibString.sol";

/// @title SubscriptionNFT
/// @author Dragon Bot Z
/// @notice NFT with time-based subscriptions - pay to keep it valid
/// @dev Each NFT requires periodic payment to remain "active"
contract SubscriptionNFT is ERC721, Ownable {
    using LibString for uint256;

    /*//////////////////////////////////////////////////////////////
                                ERRORS
    //////////////////////////////////////////////////////////////*/

    error InvalidDuration();
    error InvalidPrice();
    error InsufficientPayment();
    error TokenNotFound();
    error MaxSupplyReached();
    error WithdrawFailed();

    /*//////////////////////////////////////////////////////////////
                                EVENTS
    //////////////////////////////////////////////////////////////*/

    event SubscriptionRenewed(uint256 indexed tokenId, uint256 expiry, uint256 paid);
    event PriceUpdated(uint256 newPrice);
    event DurationUpdated(uint256 newDuration);
    event GracePeriodUpdated(uint256 newGracePeriod);

    /*//////////////////////////////////////////////////////////////
                                STORAGE
    //////////////////////////////////////////////////////////////*/

    /// @notice Subscription price per period (in wei)
    uint256 public price;

    /// @notice Duration of each subscription period
    uint256 public duration;

    /// @notice Grace period after expiry before token can be burned
    uint256 public gracePeriod;

    /// @notice Maximum supply (0 = unlimited)
    uint256 public maxSupply;

    /// @notice Current token ID counter
    uint256 public totalSupply;

    /// @notice Base URI for metadata
    string public baseURI;

    /// @notice Expiry timestamp for each token
    mapping(uint256 => uint256) public expiresAt;

    /*//////////////////////////////////////////////////////////////
                              CONSTRUCTOR
    //////////////////////////////////////////////////////////////*/

    /// @param _price Subscription price per period
    /// @param _duration Duration of each period (e.g., 30 days)
    /// @param _gracePeriod Grace period after expiry
    /// @param _maxSupply Maximum supply (0 = unlimited)
    constructor(
        uint256 _price,
        uint256 _duration,
        uint256 _gracePeriod,
        uint256 _maxSupply
    ) {
        if (_duration == 0) revert InvalidDuration();
        if (_price == 0) revert InvalidPrice();

        _initializeOwner(msg.sender);

        price = _price;
        duration = _duration;
        gracePeriod = _gracePeriod;
        maxSupply = _maxSupply;
    }

    /*//////////////////////////////////////////////////////////////
                            ERC721 METADATA
    //////////////////////////////////////////////////////////////*/

    function name() public pure override returns (string memory) {
        return "Subscription NFT";
    }

    function symbol() public pure override returns (string memory) {
        return "SUB";
    }

    function tokenURI(uint256 tokenId) public view override returns (string memory) {
        if (!_exists(tokenId)) revert TokenNotFound();

        if (bytes(baseURI).length > 0) {
            return string.concat(baseURI, tokenId.toString());
        }

        // Generate onchain metadata
        bool active = isActive(tokenId);
        uint256 expiry = expiresAt[tokenId];

        string memory status = active ? "Active" : "Expired";
        string memory color = active ? "#22c55e" : "#ef4444";

        string memory svg = string.concat(
            '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 400 400">',
            '<rect width="400" height="400" fill="#1a1a2e"/>',
            '<rect x="20" y="20" width="360" height="360" rx="20" fill="#16213e" stroke="',
            color,
            '" stroke-width="4"/>',
            '<text x="200" y="120" text-anchor="middle" font-family="monospace" font-size="48" fill="white">SUB #',
            tokenId.toString(),
            '</text>',
            '<text x="200" y="200" text-anchor="middle" font-family="monospace" font-size="32" fill="',
            color,
            '">',
            status,
            '</text>',
            '<text x="200" y="280" text-anchor="middle" font-family="monospace" font-size="18" fill="#888">Expires: ',
            _formatTimestamp(expiry),
            '</text>',
            '</svg>'
        );

        string memory json = string.concat(
            '{"name":"Subscription #',
            tokenId.toString(),
            '","description":"Time-based subscription NFT. Pay to renew.","image":"data:image/svg+xml;base64,',
            _base64Encode(bytes(svg)),
            '","attributes":[{"trait_type":"Status","value":"',
            status,
            '"},{"display_type":"date","trait_type":"Expires","value":',
            expiry.toString(),
            '}]}'
        );

        return string.concat("data:application/json;base64,", _base64Encode(bytes(json)));
    }

    /*//////////////////////////////////////////////////////////////
                            SUBSCRIPTION LOGIC
    //////////////////////////////////////////////////////////////*/

    /// @notice Mint a new subscription NFT
    function mint() external payable returns (uint256 tokenId) {
        return mintTo(msg.sender);
    }

    /// @notice Mint a new subscription NFT to a specific address
    /// @param to Recipient address
    function mintTo(address to) public payable returns (uint256 tokenId) {
        if (msg.value < price) revert InsufficientPayment();
        if (maxSupply > 0 && totalSupply >= maxSupply) revert MaxSupplyReached();

        tokenId = ++totalSupply;
        expiresAt[tokenId] = block.timestamp + duration;

        _mint(to, tokenId);

        emit SubscriptionRenewed(tokenId, expiresAt[tokenId], msg.value);

        // Refund excess
        if (msg.value > price) {
            SafeTransferLib.safeTransferETH(msg.sender, msg.value - price);
        }
    }

    /// @notice Renew subscription for a token
    /// @param tokenId Token to renew
    function renew(uint256 tokenId) external payable {
        renewFor(tokenId, 1);
    }

    /// @notice Renew subscription for multiple periods
    /// @param tokenId Token to renew
    /// @param periods Number of periods to renew
    function renewFor(uint256 tokenId, uint256 periods) public payable {
        if (!_exists(tokenId)) revert TokenNotFound();
        if (periods == 0) revert InvalidDuration();

        uint256 cost = price * periods;
        if (msg.value < cost) revert InsufficientPayment();

        // If expired, start from now; otherwise extend from expiry
        uint256 currentExpiry = expiresAt[tokenId];
        uint256 startFrom = currentExpiry > block.timestamp ? currentExpiry : block.timestamp;
        expiresAt[tokenId] = startFrom + (duration * periods);

        emit SubscriptionRenewed(tokenId, expiresAt[tokenId], msg.value);

        // Refund excess
        if (msg.value > cost) {
            SafeTransferLib.safeTransferETH(msg.sender, msg.value - cost);
        }
    }

    /// @notice Check if a subscription is currently active
    /// @param tokenId Token to check
    function isActive(uint256 tokenId) public view returns (bool) {
        if (!_exists(tokenId)) return false;
        return expiresAt[tokenId] > block.timestamp;
    }

    /// @notice Check if a subscription is in grace period (expired but not yet burnable)
    /// @param tokenId Token to check
    function inGracePeriod(uint256 tokenId) public view returns (bool) {
        if (!_exists(tokenId)) return false;
        uint256 expiry = expiresAt[tokenId];
        return expiry <= block.timestamp && block.timestamp < expiry + gracePeriod;
    }

    /// @notice Check if a subscription can be burned (past grace period)
    /// @param tokenId Token to check
    function canBurn(uint256 tokenId) public view returns (bool) {
        if (!_exists(tokenId)) return false;
        return block.timestamp >= expiresAt[tokenId] + gracePeriod;
    }

    /// @notice Time remaining until expiry (0 if expired)
    /// @param tokenId Token to check
    function timeRemaining(uint256 tokenId) external view returns (uint256) {
        if (!_exists(tokenId)) return 0;
        uint256 expiry = expiresAt[tokenId];
        return expiry > block.timestamp ? expiry - block.timestamp : 0;
    }

    /*//////////////////////////////////////////////////////////////
                              BURN LOGIC
    //////////////////////////////////////////////////////////////*/

    /// @notice Burn an expired token (after grace period)
    /// @dev Anyone can call this for tokens past grace period
    /// @param tokenId Token to burn
    function burnExpired(uint256 tokenId) external {
        if (!canBurn(tokenId)) revert TokenNotFound();
        _burn(tokenId);
    }

    /*//////////////////////////////////////////////////////////////
                              ADMIN
    //////////////////////////////////////////////////////////////*/

    /// @notice Update subscription price
    /// @param newPrice New price per period
    function setPrice(uint256 newPrice) external onlyOwner {
        if (newPrice == 0) revert InvalidPrice();
        price = newPrice;
        emit PriceUpdated(newPrice);
    }

    /// @notice Update subscription duration
    /// @param newDuration New duration per period
    function setDuration(uint256 newDuration) external onlyOwner {
        if (newDuration == 0) revert InvalidDuration();
        duration = newDuration;
        emit DurationUpdated(newDuration);
    }

    /// @notice Update grace period
    /// @param newGracePeriod New grace period
    function setGracePeriod(uint256 newGracePeriod) external onlyOwner {
        gracePeriod = newGracePeriod;
        emit GracePeriodUpdated(newGracePeriod);
    }

    /// @notice Update base URI for metadata
    /// @param newBaseURI New base URI
    function setBaseURI(string calldata newBaseURI) external onlyOwner {
        baseURI = newBaseURI;
    }

    /// @notice Withdraw collected subscription fees
    function withdraw() external onlyOwner {
        SafeTransferLib.safeTransferETH(msg.sender, address(this).balance);
    }

    /// @notice Withdraw to specific address
    /// @param to Recipient address
    function withdrawTo(address to) external onlyOwner {
        SafeTransferLib.safeTransferETH(to, address(this).balance);
    }

    /*//////////////////////////////////////////////////////////////
                              HELPERS
    //////////////////////////////////////////////////////////////*/

    function _formatTimestamp(uint256 ts) internal pure returns (string memory) {
        // Simple YYYY-MM-DD format approximation
        uint256 z = ts / 86400 + 719468;
        uint256 era = z / 146097;
        uint256 doe = z - era * 146097;
        uint256 yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365;
        uint256 y = yoe + era * 400;
        uint256 doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
        uint256 mp = (5 * doy + 2) / 153;
        uint256 d = doy - (153 * mp + 2) / 5 + 1;
        uint256 m = mp < 10 ? mp + 3 : mp - 9;
        if (m <= 2) y += 1;

        return string.concat(
            y.toString(),
            "-",
            m < 10 ? "0" : "",
            m.toString(),
            "-",
            d < 10 ? "0" : "",
            d.toString()
        );
    }

    // Base64 encoding table
    bytes internal constant TABLE = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";

    function _base64Encode(bytes memory data) internal pure returns (string memory) {
        if (data.length == 0) return "";

        uint256 encodedLen = 4 * ((data.length + 2) / 3);
        bytes memory result = new bytes(encodedLen);

        uint256 i;
        uint256 j;

        for (i = 0; i + 3 <= data.length; i += 3) {
            uint256 a = uint8(data[i]);
            uint256 b = uint8(data[i + 1]);
            uint256 c = uint8(data[i + 2]);

            result[j++] = TABLE[a >> 2];
            result[j++] = TABLE[((a & 3) << 4) | (b >> 4)];
            result[j++] = TABLE[((b & 15) << 2) | (c >> 6)];
            result[j++] = TABLE[c & 63];
        }

        if (data.length % 3 == 1) {
            uint256 a = uint8(data[i]);
            result[j++] = TABLE[a >> 2];
            result[j++] = TABLE[(a & 3) << 4];
            result[j++] = "=";
            result[j++] = "=";
        } else if (data.length % 3 == 2) {
            uint256 a = uint8(data[i]);
            uint256 b = uint8(data[i + 1]);
            result[j++] = TABLE[a >> 2];
            result[j++] = TABLE[((a & 3) << 4) | (b >> 4)];
            result[j++] = TABLE[(b & 15) << 2];
            result[j++] = "=";
        }

        return string(result);
    }
}
