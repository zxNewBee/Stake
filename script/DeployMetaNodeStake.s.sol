// SPDX-License-Identifier: MIT
pragma solidity ^0.8.13;

import "forge-std/Script.sol";
import "../src/MetaNodeStake.sol";
import "@openzeppelin/contracts/token/ERC20/ERC20.sol";

// 部署用的 MetaNode 代币
contract MetaNodeToken is ERC20 {
    constructor() ERC20("MetaNode", "MN") {
        _mint(msg.sender, 10000000 * 10**18); // 铸造 1000万代币
    }
    
    function mint(address to, uint256 amount) external {
        _mint(to, amount);
    }
}

contract DeployMetaNodeStake is Script {
    function run() external {
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(deployerPrivateKey);
        
        console.log("Deploying contracts with the account:", deployer);
        console.log("Account balance:", deployer.balance);
        
        vm.startBroadcast(deployerPrivateKey);
        
        // 部署 MetaNode 代币
        MetaNodeToken metaNodeToken = new MetaNodeToken();
        console.log("MetaNode Token deployed at:", address(metaNodeToken));
        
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
        
        // 示例：添加一个质押池（使用 USDC 作为示例）
        // 注意：在实际部署时，您需要提供真实的代币地址
        /*
        address usdcAddress = 0xA0b86a33E6441c8C06DDD12335682c122a5a56a5; // 示例地址
        stakeContract.addPool(
            usdcAddress,
            100,           // 权重
            100 * 10**6,   // 最小质押金额 (100 USDC)
            100            // 锁定区块数
        );
        console.log("Added USDC pool");
        */
        
        vm.stopBroadcast();
        
        console.log("Deployment completed successfully!");
        console.log("MetaNode Token:", address(metaNodeToken));
        console.log("MetaNodeStake:", address(stakeContract));
        console.log("Admin:", deployer);
    }
}
