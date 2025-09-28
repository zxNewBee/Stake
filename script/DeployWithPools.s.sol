// SPDX-License-Identifier: MIT
pragma solidity ^0.8.13;

import "forge-std/Script.sol";
import "../src/MetaNodeStake.sol";
import "@openzeppelin/contracts/token/ERC20/ERC20.sol";

// 部署用的测试代币
contract TestToken is ERC20 {
    uint8 private _decimals;
    
    constructor(string memory name, string memory symbol, uint8 decimals_) ERC20(name, symbol) {
        _decimals = decimals_;
        _mint(msg.sender, 10000000 * 10**decimals_); // 铸造 1000万代币
    }
    
    function decimals() public view virtual override returns (uint8) {
        return _decimals;
    }
    
    function mint(address to, uint256 amount) external {
        _mint(to, amount);
    }
}

contract DeployWithPools is Script {
    function run() external {
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(deployerPrivateKey);
        
        console.log("Deploying contracts with the account:", deployer);
        console.log("Account balance:", deployer.balance);
        
        vm.startBroadcast(deployerPrivateKey);
        
        // 部署 MetaNode 代币
        TestToken metaNodeToken = new TestToken("MetaNode", "MN", 18);
        console.log("MetaNode Token deployed at:", address(metaNodeToken));
        
        // 部署测试质押代币
        TestToken usdcToken = new TestToken("USD Coin", "USDC", 6);
        TestToken wethToken = new TestToken("Wrapped Ether", "WETH", 18);
        TestToken daiToken = new TestToken("Dai Stablecoin", "DAI", 18);
        
        console.log("USDC Token deployed at:", address(usdcToken));
        console.log("WETH Token deployed at:", address(wethToken));
        console.log("DAI Token deployed at:", address(daiToken));
        
        // 部署 MetaNodeStake 合约
        MetaNodeStake stakeContract = new MetaNodeStake();
        console.log("MetaNodeStake deployed at:", address(stakeContract));
        
        // 初始化合约
        stakeContract.initialize(address(metaNodeToken), deployer);
        console.log("MetaNodeStake initialized");
        
        // 给质押合约分配 MetaNode 代币作为奖励池
        uint256 rewardAmount = 5000000 * 10**18; // 500万代币
        metaNodeToken.transfer(address(stakeContract), rewardAmount);
        console.log("Transferred", rewardAmount / 10**18, "MetaNode tokens to stake contract");
        
        // 添加质押池
        // USDC 池 - 权重 100，最小质押 100 USDC，锁定 100 区块
        stakeContract.addPool(
            address(usdcToken),
            100,           // 权重
            100 * 10**6,   // 最小质押金额 (100 USDC)
            100            // 锁定区块数
        );
        console.log("Added USDC pool");
        
        // WETH 池 - 权重 200，最小质押 0.1 WETH，锁定 200 区块
        stakeContract.addPool(
            address(wethToken),
            200,           // 权重
            1 * 10**17,    // 最小质押金额 (0.1 WETH)
            200            // 锁定区块数
        );
        console.log("Added WETH pool");
        
        // DAI 池 - 权重 150，最小质押 100 DAI，锁定 150 区块
        stakeContract.addPool(
            address(daiToken),
            150,           // 权重
            100 * 10**18,  // 最小质押金额 (100 DAI)
            150            // 锁定区块数
        );
        console.log("Added DAI pool");
        
        // 设置每个区块的 MetaNode 奖励
        stakeContract.setMetaNodePerBlock(1 ether);
        console.log("Set MetaNode per block to 1 ether");
        
        vm.stopBroadcast();
        
        console.log("\n=== Deployment Summary ===");
        console.log("MetaNode Token:", address(metaNodeToken));
        console.log("USDC Token:", address(usdcToken));
        console.log("WETH Token:", address(wethToken));
        console.log("DAI Token:", address(daiToken));
        console.log("MetaNodeStake:", address(stakeContract));
        console.log("Admin:", deployer);
        console.log("Total pools:", stakeContract.poolLength());
        console.log("Total weight:", stakeContract.totalWeight());
        console.log("MetaNode per block:", stakeContract.metaNodePerBlock());
        
        console.log("\n=== Pool Information ===");
        for (uint256 i = 0; i < 3; i++) {
            (MetaNodeStake.PoolInfo memory pool) = stakeContract.poolInfo(i);
            console.log("Pool", i, ":");
            console.log("  Token:", address(pool.stTokenAddress));
            console.log("  Weight:", pool.poolWeight);
            console.log("  Min Deposit:", pool.minDepositAmount);
            console.log("  Locked Blocks:", pool.unstakeLockedBlocks);
        }
    }
}
