// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test, console2} from "forge-std/Test.sol";
import {SubscriptionNFT} from "../src/SubscriptionNFT.sol";

contract SubscriptionNFTTest is Test {
    SubscriptionNFT public nft;

    address owner = address(this);
    address alice = address(0xA11CE);
    address bob = address(0xB0B);

    uint256 constant PRICE = 0.01 ether;
    uint256 constant DURATION = 30 days;
    uint256 constant GRACE_PERIOD = 7 days;
    uint256 constant MAX_SUPPLY = 1000;

    event SubscriptionRenewed(uint256 indexed tokenId, uint256 expiry, uint256 paid);
    event PriceUpdated(uint256 newPrice);
    event DurationUpdated(uint256 newDuration);
    event GracePeriodUpdated(uint256 newGracePeriod);

    function setUp() public {
        nft = new SubscriptionNFT(PRICE, DURATION, GRACE_PERIOD, MAX_SUPPLY);
        vm.deal(alice, 100 ether);
        vm.deal(bob, 100 ether);
    }

    /*//////////////////////////////////////////////////////////////
                              MINT TESTS
    //////////////////////////////////////////////////////////////*/

    function test_mint() public {
        vm.prank(alice);
        uint256 tokenId = nft.mint{value: PRICE}();

        assertEq(tokenId, 1);
        assertEq(nft.ownerOf(1), alice);
        assertEq(nft.totalSupply(), 1);
        assertTrue(nft.isActive(1));
        assertEq(nft.expiresAt(1), block.timestamp + DURATION);
    }

    function test_mintTo() public {
        vm.prank(alice);
        uint256 tokenId = nft.mintTo{value: PRICE}(bob);

        assertEq(tokenId, 1);
        assertEq(nft.ownerOf(1), bob);
    }

    function test_mint_refundsExcess() public {
        uint256 balanceBefore = alice.balance;

        vm.prank(alice);
        nft.mint{value: 1 ether}();

        uint256 balanceAfter = alice.balance;
        assertEq(balanceBefore - balanceAfter, PRICE);
    }

    function test_mint_revertInsufficientPayment() public {
        vm.prank(alice);
        vm.expectRevert(SubscriptionNFT.InsufficientPayment.selector);
        nft.mint{value: PRICE - 1}();
    }

    function test_mint_revertMaxSupply() public {
        // Create NFT with max supply of 2
        SubscriptionNFT limitedNft = new SubscriptionNFT(PRICE, DURATION, GRACE_PERIOD, 2);

        vm.startPrank(alice);
        limitedNft.mint{value: PRICE}();
        limitedNft.mint{value: PRICE}();

        vm.expectRevert(SubscriptionNFT.MaxSupplyReached.selector);
        limitedNft.mint{value: PRICE}();
        vm.stopPrank();
    }

    function test_mint_emitsEvent() public {
        vm.prank(alice);
        vm.expectEmit(true, false, false, true);
        emit SubscriptionRenewed(1, block.timestamp + DURATION, PRICE);
        nft.mint{value: PRICE}();
    }

    /*//////////////////////////////////////////////////////////////
                             RENEW TESTS
    //////////////////////////////////////////////////////////////*/

    function test_renew() public {
        vm.prank(alice);
        nft.mint{value: PRICE}();

        uint256 originalExpiry = nft.expiresAt(1);

        vm.prank(bob);
        nft.renew{value: PRICE}(1);

        assertEq(nft.expiresAt(1), originalExpiry + DURATION);
    }

    function test_renewFor_multiplePeriods() public {
        vm.prank(alice);
        nft.mint{value: PRICE}();

        uint256 originalExpiry = nft.expiresAt(1);

        vm.prank(bob);
        nft.renewFor{value: PRICE * 3}(1, 3);

        assertEq(nft.expiresAt(1), originalExpiry + (DURATION * 3));
    }

    function test_renew_afterExpiry() public {
        vm.prank(alice);
        nft.mint{value: PRICE}();

        // Fast forward past expiry
        vm.warp(block.timestamp + DURATION + 1);
        assertFalse(nft.isActive(1));

        // Renew should start from now
        uint256 renewTime = block.timestamp;
        vm.prank(bob);
        nft.renew{value: PRICE}(1);

        assertEq(nft.expiresAt(1), renewTime + DURATION);
        assertTrue(nft.isActive(1));
    }

    function test_renew_refundsExcess() public {
        vm.prank(alice);
        nft.mint{value: PRICE}();

        uint256 balanceBefore = bob.balance;
        vm.prank(bob);
        nft.renew{value: 1 ether}(1);
        uint256 balanceAfter = bob.balance;

        assertEq(balanceBefore - balanceAfter, PRICE);
    }

    function test_renew_revertInsufficientPayment() public {
        vm.prank(alice);
        nft.mint{value: PRICE}();

        vm.prank(bob);
        vm.expectRevert(SubscriptionNFT.InsufficientPayment.selector);
        nft.renew{value: PRICE - 1}(1);
    }

    function test_renew_revertNonexistentToken() public {
        vm.prank(alice);
        vm.expectRevert(SubscriptionNFT.TokenNotFound.selector);
        nft.renew{value: PRICE}(999);
    }

    /*//////////////////////////////////////////////////////////////
                         STATUS CHECK TESTS
    //////////////////////////////////////////////////////////////*/

    function test_isActive() public {
        vm.prank(alice);
        nft.mint{value: PRICE}();

        assertTrue(nft.isActive(1));

        // Just before expiry
        vm.warp(block.timestamp + DURATION - 1);
        assertTrue(nft.isActive(1));

        // At expiry
        vm.warp(block.timestamp + 1);
        assertFalse(nft.isActive(1));
    }

    function test_inGracePeriod() public {
        vm.prank(alice);
        nft.mint{value: PRICE}();

        // Before expiry - not in grace
        assertFalse(nft.inGracePeriod(1));

        // At expiry - in grace
        vm.warp(block.timestamp + DURATION);
        assertTrue(nft.inGracePeriod(1));

        // Just before grace ends
        vm.warp(block.timestamp + GRACE_PERIOD - 1);
        assertTrue(nft.inGracePeriod(1));

        // Grace period ends
        vm.warp(block.timestamp + 1);
        assertFalse(nft.inGracePeriod(1));
    }

    function test_canBurn() public {
        vm.prank(alice);
        nft.mint{value: PRICE}();

        // Active - can't burn
        assertFalse(nft.canBurn(1));

        // In grace - can't burn
        vm.warp(block.timestamp + DURATION);
        assertFalse(nft.canBurn(1));

        // Past grace - can burn
        vm.warp(block.timestamp + GRACE_PERIOD);
        assertTrue(nft.canBurn(1));
    }

    function test_timeRemaining() public {
        vm.prank(alice);
        nft.mint{value: PRICE}();

        assertEq(nft.timeRemaining(1), DURATION);

        vm.warp(block.timestamp + 10 days);
        assertEq(nft.timeRemaining(1), DURATION - 10 days);

        vm.warp(block.timestamp + 21 days);
        assertEq(nft.timeRemaining(1), 0);
    }

    /*//////////////////////////////////////////////////////////////
                              BURN TESTS
    //////////////////////////////////////////////////////////////*/

    function test_burnExpired() public {
        vm.prank(alice);
        nft.mint{value: PRICE}();

        // Fast forward past grace
        vm.warp(block.timestamp + DURATION + GRACE_PERIOD);

        // Anyone can burn
        vm.prank(bob);
        nft.burnExpired(1);

        vm.expectRevert();
        nft.ownerOf(1);
    }

    function test_burnExpired_revertNotBurnable() public {
        vm.prank(alice);
        nft.mint{value: PRICE}();

        // In grace period - not burnable
        vm.warp(block.timestamp + DURATION + GRACE_PERIOD - 1);

        vm.prank(bob);
        vm.expectRevert(SubscriptionNFT.TokenNotFound.selector);
        nft.burnExpired(1);
    }

    /*//////////////////////////////////////////////////////////////
                             ADMIN TESTS
    //////////////////////////////////////////////////////////////*/

    function test_setPrice() public {
        uint256 newPrice = 0.02 ether;

        vm.expectEmit(false, false, false, true);
        emit PriceUpdated(newPrice);
        nft.setPrice(newPrice);

        assertEq(nft.price(), newPrice);
    }

    function test_setPrice_revertZero() public {
        vm.expectRevert(SubscriptionNFT.InvalidPrice.selector);
        nft.setPrice(0);
    }

    function test_setPrice_revertNotOwner() public {
        vm.prank(alice);
        vm.expectRevert();
        nft.setPrice(0.02 ether);
    }

    function test_setDuration() public {
        uint256 newDuration = 60 days;

        vm.expectEmit(false, false, false, true);
        emit DurationUpdated(newDuration);
        nft.setDuration(newDuration);

        assertEq(nft.duration(), newDuration);
    }

    function test_setGracePeriod() public {
        uint256 newGrace = 14 days;

        vm.expectEmit(false, false, false, true);
        emit GracePeriodUpdated(newGrace);
        nft.setGracePeriod(newGrace);

        assertEq(nft.gracePeriod(), newGrace);
    }

    function test_setBaseURI() public {
        nft.setBaseURI("https://api.example.com/token/");
        assertEq(nft.baseURI(), "https://api.example.com/token/");
    }

    function test_withdraw() public {
        vm.prank(alice);
        nft.mint{value: PRICE}();
        vm.prank(bob);
        nft.mint{value: PRICE}();

        uint256 balanceBefore = owner.balance;
        nft.withdraw();
        uint256 balanceAfter = owner.balance;

        assertEq(balanceAfter - balanceBefore, PRICE * 2);
    }

    function test_withdrawTo() public {
        vm.prank(alice);
        nft.mint{value: PRICE}();

        address recipient = address(0xDEAD);
        uint256 balanceBefore = recipient.balance;
        nft.withdrawTo(recipient);
        uint256 balanceAfter = recipient.balance;

        assertEq(balanceAfter - balanceBefore, PRICE);
    }

    /*//////////////////////////////////////////////////////////////
                           METADATA TESTS
    //////////////////////////////////////////////////////////////*/

    function test_tokenURI_active() public {
        vm.prank(alice);
        nft.mint{value: PRICE}();

        string memory uri = nft.tokenURI(1);
        assertTrue(bytes(uri).length > 0);
        // Should start with data URI
        assertEq(_substring(uri, 0, 29), "data:application/json;base64,");
    }

    function test_tokenURI_expired() public {
        vm.prank(alice);
        nft.mint{value: PRICE}();

        vm.warp(block.timestamp + DURATION + 1);

        string memory uri = nft.tokenURI(1);
        assertTrue(bytes(uri).length > 0);
    }

    function test_tokenURI_revertNonexistent() public {
        vm.expectRevert(SubscriptionNFT.TokenNotFound.selector);
        nft.tokenURI(999);
    }

    function test_tokenURI_withBaseURI() public {
        nft.setBaseURI("https://api.example.com/token/");

        vm.prank(alice);
        nft.mint{value: PRICE}();

        string memory uri = nft.tokenURI(1);
        assertEq(uri, "https://api.example.com/token/1");
    }

    function test_name() public view {
        assertEq(nft.name(), "Subscription NFT");
    }

    function test_symbol() public view {
        assertEq(nft.symbol(), "SUB");
    }

    /*//////////////////////////////////////////////////////////////
                         CONSTRUCTOR TESTS
    //////////////////////////////////////////////////////////////*/

    function test_constructor_revertZeroDuration() public {
        vm.expectRevert(SubscriptionNFT.InvalidDuration.selector);
        new SubscriptionNFT(PRICE, 0, GRACE_PERIOD, MAX_SUPPLY);
    }

    function test_constructor_revertZeroPrice() public {
        vm.expectRevert(SubscriptionNFT.InvalidPrice.selector);
        new SubscriptionNFT(0, DURATION, GRACE_PERIOD, MAX_SUPPLY);
    }

    function test_constructor_unlimitedSupply() public {
        SubscriptionNFT unlimited = new SubscriptionNFT(PRICE, DURATION, GRACE_PERIOD, 0);
        assertEq(unlimited.maxSupply(), 0);

        // Can mint many
        for (uint256 i = 0; i < 100; i++) {
            vm.prank(alice);
            unlimited.mint{value: PRICE}();
        }
        assertEq(unlimited.totalSupply(), 100);
    }

    /*//////////////////////////////////////////////////////////////
                              HELPERS
    //////////////////////////////////////////////////////////////*/

    function _substring(string memory str, uint256 start, uint256 len) internal pure returns (string memory) {
        bytes memory strBytes = bytes(str);
        bytes memory result = new bytes(len);
        for (uint256 i = 0; i < len; i++) {
            result[i] = strBytes[start + i];
        }
        return string(result);
    }

    // Allow receiving ETH for withdraw tests
    receive() external payable {}
}
