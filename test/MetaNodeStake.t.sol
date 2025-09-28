// SPDX-License-Identifier: MIT
pragma solidity ^0.8.13;

import "forge-std/Test.sol";
import "../src/MetaNodeStake.sol";
import "@openzeppelin/contracts/token/ERC20/ERC20.sol";

// 测试用的 ERC20 代币
contract MockERC20 is ERC20 {
    constructor(string memory name, string memory symbol) ERC20(name, symbol) {
        _mint(msg.sender, 1000000 * 10**18); // 铸造 100万代币
    }
    
    function mint(address to, uint256 amount) external {
        _mint(to, amount);
    }
}

contract MetaNodeStakeTest is Test {
    MetaNodeStake public stakeContract;
    MockERC20 public metaNodeToken;
    MockERC20 public stToken1;
    MockERC20 public stToken2;
    
    address public admin = address(0x1);
    address public user1 = address(0x2);
    address public user2 = address(0x3);
    
    uint256 public constant INITIAL_META_NODE = 1000000 * 10**18;
    uint256 public constant STAKE_AMOUNT = 1000 * 10**18;
    uint256 public constant POOL_WEIGHT = 100;
    uint256 public constant MIN_DEPOSIT = 100 * 10**18;
    uint256 public constant LOCKED_BLOCKS = 100;
    
    function setUp() public {
        // 部署测试代币
        vm.startPrank(admin);
        metaNodeToken = new MockERC20("MetaNode", "MN");
        stToken1 = new MockERC20("Stake Token 1", "ST1");
        stToken2 = new MockERC20("Stake Token 2", "ST2");
        
        // 部署质押合约
        stakeContract = new MetaNodeStake();
        stakeContract.initialize(address(metaNodeToken), admin);
        
        // 给用户分配代币
        stToken1.mint(user1, 10000 * 10**18);
        stToken1.mint(user2, 10000 * 10**18);
        stToken2.mint(user1, 10000 * 10**18);
        stToken2.mint(user2, 10000 * 10**18);
        
        // 给质押合约分配 MetaNode 代币作为奖励
        metaNodeToken.mint(address(stakeContract), INITIAL_META_NODE);
        
        vm.stopPrank();
        
        // 用户授权代币
        vm.startPrank(user1);
        stToken1.approve(address(stakeContract), type(uint256).max);
        stToken2.approve(address(stakeContract), type(uint256).max);
        vm.stopPrank();
        
        vm.startPrank(user2);
        stToken1.approve(address(stakeContract), type(uint256).max);
        stToken2.approve(address(stakeContract), type(uint256).max);
        vm.stopPrank();
    }
    
    function testInitialization() public {
        assertEq(address(stakeContract.metaNodeToken()), address(metaNodeToken));
        assertEq(stakeContract.metaNodePerBlock(), 1 ether);
        assertTrue(stakeContract.hasRole(stakeContract.ADMIN_ROLE(), admin));
        assertTrue(stakeContract.hasRole(stakeContract.UPGRADER_ROLE(), admin));
    }
    
    function testAddPool() public {
        vm.startPrank(admin);
        
        // 添加第一个质押池
        stakeContract.addPool(
            address(stToken1),
            POOL_WEIGHT,
            MIN_DEPOSIT,
            LOCKED_BLOCKS
        );
        
        // 验证池信息
        (MetaNodeStake.PoolInfo memory pool) = stakeContract.poolInfo(0);
        assertEq(address(pool.stTokenAddress), address(stToken1));
        assertEq(pool.poolWeight, POOL_WEIGHT);
        assertEq(pool.minDepositAmount, MIN_DEPOSIT);
        assertEq(pool.unstakeLockedBlocks, LOCKED_BLOCKS);
        assertEq(stakeContract.totalWeight(), POOL_WEIGHT);
        
        vm.stopPrank();
    }
    
    function testStake() public {
        // 先添加池
        vm.startPrank(admin);
        stakeContract.addPool(
            address(stToken1),
            POOL_WEIGHT,
            MIN_DEPOSIT,
            LOCKED_BLOCKS
        );
        vm.stopPrank();
        
        // 用户质押
        vm.startPrank(user1);
        stakeContract.stake(0, STAKE_AMOUNT);
        
        // 验证用户信息
        (MetaNodeStake.UserInfo memory user) = stakeContract.userInfo(0, user1);
        assertEq(user.stAmount, STAKE_AMOUNT);
        
        // 验证池信息
        (MetaNodeStake.PoolInfo memory pool) = stakeContract.poolInfo(0);
        assertEq(pool.stTokenAmount, STAKE_AMOUNT);
        
        vm.stopPrank();
    }
    
    function testStakeInsufficientAmount() public {
        vm.startPrank(admin);
        stakeContract.addPool(
            address(stToken1),
            POOL_WEIGHT,
            MIN_DEPOSIT,
            LOCKED_BLOCKS
        );
        vm.stopPrank();
        
        vm.startPrank(user1);
        // 尝试质押少于最小金额
        vm.expectRevert(MetaNodeStake.InsufficientAmount.selector);
        stakeContract.stake(0, MIN_DEPOSIT - 1);
        vm.stopPrank();
    }
    
    function testUnstake() public {
        // 先添加池并质押
        vm.startPrank(admin);
        stakeContract.addPool(
            address(stToken1),
            POOL_WEIGHT,
            MIN_DEPOSIT,
            LOCKED_BLOCKS
        );
        vm.stopPrank();
        
        vm.startPrank(user1);
        stakeContract.stake(0, STAKE_AMOUNT);
        
        uint256 unstakeAmount = STAKE_AMOUNT / 2;
        stakeContract.unstake(0, unstakeAmount);
        
        // 验证用户信息
        (MetaNodeStake.UserInfo memory user) = stakeContract.userInfo(0, user1);
        assertEq(user.stAmount, STAKE_AMOUNT - unstakeAmount);
        assertEq(user.requests.length, 1);
        assertEq(user.requests[0].amount, unstakeAmount);
        assertEq(user.requests[0].unlockBlock, block.number + LOCKED_BLOCKS);
        
        vm.stopPrank();
    }
    
    function testWithdraw() public {
        // 先添加池并质押
        vm.startPrank(admin);
        stakeContract.addPool(
            address(stToken1),
            POOL_WEIGHT,
            MIN_DEPOSIT,
            LOCKED_BLOCKS
        );
        vm.stopPrank();
        
        vm.startPrank(user1);
        stakeContract.stake(0, STAKE_AMOUNT);
        stakeContract.unstake(0, STAKE_AMOUNT / 2);
        
        uint256 balanceBefore = stToken1.balanceOf(user1);
        
        // 跳过锁定区块
        vm.roll(block.number + LOCKED_BLOCKS + 1);
        
        // 提取代币
        stakeContract.withdraw(0, 0);
        
        uint256 balanceAfter = stToken1.balanceOf(user1);
        assertEq(balanceAfter - balanceBefore, STAKE_AMOUNT / 2);
        
        // 验证请求已被移除
        (MetaNodeStake.UserInfo memory user) = stakeContract.userInfo(0, user1);
        assertEq(user.requests.length, 0);
        
        vm.stopPrank();
    }
    
    function testClaimRewards() public {
        // 先添加池并质押
        vm.startPrank(admin);
        stakeContract.addPool(
            address(stToken1),
            POOL_WEIGHT,
            MIN_DEPOSIT,
            LOCKED_BLOCKS
        );
        vm.stopPrank();
        
        vm.startPrank(user1);
        stakeContract.stake(0, STAKE_AMOUNT);
        
        // 跳过一些区块以产生奖励
        vm.roll(block.number + 10);
        
        uint256 balanceBefore = metaNodeToken.balanceOf(user1);
        
        // 领取奖励
        stakeContract.claimRewards(0);
        
        uint256 balanceAfter = metaNodeToken.balanceOf(user1);
        assertTrue(balanceAfter > balanceBefore);
        
        vm.stopPrank();
    }
    
    function testEmergencyWithdraw() public {
        // 先添加池并质押
        vm.startPrank(admin);
        stakeContract.addPool(
            address(stToken1),
            POOL_WEIGHT,
            MIN_DEPOSIT,
            LOCKED_BLOCKS
        );
        vm.stopPrank();
        
        vm.startPrank(user1);
        stakeContract.stake(0, STAKE_AMOUNT);
        
        uint256 balanceBefore = stToken1.balanceOf(user1);
        
        // 紧急提取
        stakeContract.emergencyWithdraw(0);
        
        uint256 balanceAfter = stToken1.balanceOf(user1);
        assertEq(balanceAfter - balanceBefore, STAKE_AMOUNT);
        
        // 验证用户信息被清零
        (MetaNodeStake.UserInfo memory user) = stakeContract.userInfo(0, user1);
        assertEq(user.stAmount, 0);
        assertEq(user.finishedMetaNode, 0);
        assertEq(user.pendingMetaNode, 0);
        assertEq(user.requests.length, 0);
        
        vm.stopPrank();
    }
    
    function testUpdatePool() public {
        vm.startPrank(admin);
        
        // 添加池
        stakeContract.addPool(
            address(stToken1),
            POOL_WEIGHT,
            MIN_DEPOSIT,
            LOCKED_BLOCKS
        );
        
        // 更新池配置
        uint256 newWeight = 200;
        uint256 newMinDeposit = 200 * 10**18;
        uint256 newLockedBlocks = 200;
        
        stakeContract.updatePool(0, newWeight, newMinDeposit, newLockedBlocks);
        
        // 验证更新
        (MetaNodeStake.PoolInfo memory pool) = stakeContract.poolInfo(0);
        assertEq(pool.poolWeight, newWeight);
        assertEq(pool.minDepositAmount, newMinDeposit);
        assertEq(pool.unstakeLockedBlocks, newLockedBlocks);
        assertEq(stakeContract.totalWeight(), newWeight);
        
        vm.stopPrank();
    }
    
    function testSetMetaNodePerBlock() public {
        vm.startPrank(admin);
        
        uint256 newRate = 2 ether;
        stakeContract.setMetaNodePerBlock(newRate);
        
        assertEq(stakeContract.metaNodePerBlock(), newRate);
        
        vm.stopPrank();
    }
    
    function testSetPauseStatus() public {
        vm.startPrank(admin);
        
        stakeContract.setPauseStatus(true, true, true);
        
        assertTrue(stakeContract.stakePaused());
        assertTrue(stakeContract.unstakePaused());
        assertTrue(stakeContract.claimPaused());
        
        vm.stopPrank();
    }
    
    function testAccessControl() public {
        // 非管理员尝试添加池
        vm.startPrank(user1);
        vm.expectRevert();
        stakeContract.addPool(
            address(stToken1),
            POOL_WEIGHT,
            MIN_DEPOSIT,
            LOCKED_BLOCKS
        );
        vm.stopPrank();
        
        // 非管理员尝试更新池
        vm.startPrank(user1);
        vm.expectRevert();
        stakeContract.updatePool(0, 200, MIN_DEPOSIT, LOCKED_BLOCKS);
        vm.stopPrank();
    }
    
    function testMultiplePools() public {
        vm.startPrank(admin);
        
        // 添加两个池
        stakeContract.addPool(
            address(stToken1),
            POOL_WEIGHT,
            MIN_DEPOSIT,
            LOCKED_BLOCKS
        );
        
        stakeContract.addPool(
            address(stToken2),
            POOL_WEIGHT * 2,
            MIN_DEPOSIT,
            LOCKED_BLOCKS
        );
        
        assertEq(stakeContract.poolLength(), 2);
        assertEq(stakeContract.totalWeight(), POOL_WEIGHT * 3);
        
        vm.stopPrank();
        
        // 用户在不同池中质押
        vm.startPrank(user1);
        stakeContract.stake(0, STAKE_AMOUNT);
        stakeContract.stake(1, STAKE_AMOUNT);
        
        // 验证两个池的质押
        (MetaNodeStake.UserInfo memory user1) = stakeContract.userInfo(0, user1);
        (MetaNodeStake.UserInfo memory user2) = stakeContract.userInfo(1, user1);
        
        assertEq(user1.stAmount, STAKE_AMOUNT);
        assertEq(user2.stAmount, STAKE_AMOUNT);
        
        vm.stopPrank();
    }
    
    function testPendingRewards() public {
        vm.startPrank(admin);
        stakeContract.addPool(
            address(stToken1),
            POOL_WEIGHT,
            MIN_DEPOSIT,
            LOCKED_BLOCKS
        );
        vm.stopPrank();
        
        vm.startPrank(user1);
        stakeContract.stake(0, STAKE_AMOUNT);
        
        // 跳过一些区块
        vm.roll(block.number + 10);
        
        uint256 pending = stakeContract.pendingRewards(0, user1);
        assertTrue(pending > 0);
        
        vm.stopPrank();
    }
}
