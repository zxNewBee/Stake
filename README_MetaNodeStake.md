# MetaNodeStake 质押系统

MetaNodeStake 是一个基于区块链的质押系统，支持多种代币的质押，并基于用户质押的代币数量和时间长度分配 MetaNode 代币作为奖励。

## 功能特性

### 核心功能
- **多代币质押**: 支持多种 ERC20 代币的质押
- **动态奖励分配**: 基于池权重和质押时间计算奖励
- **灵活解锁机制**: 支持锁定期和解质押请求
- **角色权限管理**: 基于 OpenZeppelin AccessControl 的权限系统
- **暂停机制**: 可独立控制质押、解质押、领取等操作

### 安全特性
- **重入攻击保护**: 使用 ReentrancyGuard
- **输入验证**: 严格的参数验证和边界检查
- **访问控制**: 基于角色的权限管理
- **暂停功能**: 紧急情况下可暂停特定操作

## 合约架构

### 主要合约
- `MetaNodeStake.sol`: 主质押合约
- `DeployMetaNodeStake.s.sol`: 基础部署脚本
- `DeployWithPools.s.sol`: 带示例池的部署脚本

### 数据结构

#### PoolInfo (质押池信息)
```solidity
struct PoolInfo {
    IERC20 stTokenAddress;        // 质押代币地址
    uint256 poolWeight;           // 质押池权重
    uint256 lastRewardBlock;      // 最后一次计算奖励的区块号
    uint256 accMetaNodePerST;     // 每个质押代币累积的 MetaNode 数量
    uint256 stTokenAmount;        // 池中的总质押代币量
    uint256 minDepositAmount;     // 最小质押金额
    uint256 unstakeLockedBlocks;  // 解除质押的锁定区块数
}
```

#### UserInfo (用户信息)
```solidity
struct UserInfo {
    uint256 stAmount;             // 用户质押的代币数量
    uint256 finishedMetaNode;     // 已分配的 MetaNode 数量
    uint256 pendingMetaNode;      // 待领取的 MetaNode 数量
    UnstakeRequest[] requests;    // 解质押请求列表
}
```

#### UnstakeRequest (解质押请求)
```solidity
struct UnstakeRequest {
    uint256 amount;               // 解质押数量
    uint256 unlockBlock;          // 解锁区块
}
```

## 部署指南

### 环境准备
1. 安装 Foundry
```bash
curl -L https://foundry.paradigm.xyz | bash
foundryup
```

2. 克隆项目并安装依赖
```bash
git clone <repository-url>
cd Stake
forge install OpenZeppelin/openzeppelin-contracts
```

### 部署步骤

#### 1. 基础部署
```bash
# 设置私钥环境变量
export PRIVATE_KEY=your_private_key_here

# 部署基础合约
forge script script/DeployMetaNodeStake.s.sol --rpc-url <rpc_url> --broadcast --verify
```

#### 2. 带示例池的部署
```bash
# 部署包含示例质押池的合约
forge script script/DeployWithPools.s.sol --rpc-url <rpc_url> --broadcast --verify
```

### 部署后配置

1. **添加质押池**
```solidity
// 只有管理员可以执行
stakeContract.addPool(
    tokenAddress,    // 质押代币地址
    weight,          // 池权重
    minDeposit,      // 最小质押金额
    lockedBlocks     // 锁定区块数
);
```

2. **设置奖励率**
```solidity
// 设置每个区块的 MetaNode 奖励
stakeContract.setMetaNodePerBlock(1 ether);
```

## 使用指南

### 用户操作

#### 1. 质押代币
```solidity
// 首先需要授权代币给合约
token.approve(stakeContractAddress, amount);

// 然后进行质押
stakeContract.stake(poolId, amount);
```

#### 2. 解除质押
```solidity
// 创建解质押请求
stakeContract.unstake(poolId, amount);

// 等待锁定期结束后提取
stakeContract.withdraw(poolId, requestIndex);
```

#### 3. 领取奖励
```solidity
// 领取累积的 MetaNode 奖励
stakeContract.claimRewards(poolId);
```

#### 4. 紧急提取
```solidity
// 紧急提取所有质押代币（不领取奖励）
stakeContract.emergencyWithdraw(poolId);
```

### 管理员操作

#### 1. 添加质押池
```solidity
stakeContract.addPool(
    address(stToken),
    100,              // 权重
    100 * 10**18,     // 最小质押金额
    100               // 锁定区块数
);
```

#### 2. 更新池配置
```solidity
stakeContract.updatePool(
    poolId,
    newWeight,
    newMinDeposit,
    newLockedBlocks
);
```

#### 3. 设置奖励率
```solidity
stakeContract.setMetaNodePerBlock(2 ether);
```

#### 4. 暂停操作
```solidity
stakeContract.setPauseStatus(
    true,  // 暂停质押
    false, // 允许解质押
    false  // 允许领取奖励
);
```

## 测试

### 运行测试
```bash
# 运行所有测试
forge test

# 运行特定测试
forge test --match-test testStake

# 运行测试并显示 gas 使用情况
forge test --gas-report
```

### 测试覆盖
- 合约初始化和权限设置
- 质押和解质押功能
- 奖励计算和领取
- 管理员功能
- 访问控制
- 边界条件和错误处理

## 事件监听

### 主要事件
```solidity
event Staked(address indexed user, uint256 indexed pid, uint256 amount);
event Unstaked(address indexed user, uint256 indexed pid, uint256 amount, uint256 unlockBlock);
event Claimed(address indexed user, uint256 indexed pid, uint256 amount);
event RewardsClaimed(address indexed user, uint256 indexed pid, uint256 amount);
event PoolAdded(uint256 indexed pid, address stToken, uint256 weight, uint256 minDeposit, uint256 lockedBlocks);
```

### 前端集成示例
```javascript
// 监听质押事件
stakeContract.on("Staked", (user, pid, amount) => {
    console.log(`User ${user} staked ${amount} in pool ${pid}`);
});

// 监听奖励领取事件
stakeContract.on("RewardsClaimed", (user, pid, amount) => {
    console.log(`User ${user} claimed ${amount} rewards from pool ${pid}`);
});
```

## 安全考虑

### 已实现的安全措施
1. **重入攻击保护**: 使用 OpenZeppelin ReentrancyGuard
2. **访问控制**: 基于角色的权限管理
3. **输入验证**: 严格的参数验证
4. **暂停机制**: 紧急情况下可暂停操作
5. **状态锁定**: 防止状态不一致

### 建议的安全实践
1. 定期审计合约代码
2. 使用多签钱包管理管理员权限
3. 监控异常交易和事件
4. 定期更新依赖库
5. 实施渐进式部署策略

## 升级和维护

### 合约升级
合约使用 OpenZeppelin 的 Initializable 模式，支持代理升级：
1. 部署新的实现合约
2. 通过代理合约升级到新实现
3. 只有 UPGRADER_ROLE 可以执行升级

### 维护操作
1. **监控奖励池余额**: 确保有足够的 MetaNode 代币支付奖励
2. **调整奖励率**: 根据市场情况调整每个区块的奖励
3. **添加新池**: 根据需求添加新的质押代币池
4. **更新池配置**: 调整权重、最小质押金额等参数

## 故障排除

### 常见问题

#### 1. 质押失败
- 检查代币授权是否足够
- 确认质押金额大于最小要求
- 验证合约是否被暂停

#### 2. 无法领取奖励
- 确认有可领取的奖励
- 检查合约是否被暂停
- 验证 MetaNode 代币余额

#### 3. 解质押请求未解锁
- 检查当前区块号是否超过解锁区块
- 确认锁定期设置

### 调试工具
```bash
# 查看合约状态
cast call <contract_address> "poolLength()" --rpc-url <rpc_url>

# 查看用户信息
cast call <contract_address> "userInfo(uint256,address)" <pool_id> <user_address> --rpc-url <rpc_url>

# 查看待领取奖励
cast call <contract_address> "pendingRewards(uint256,address)" <pool_id> <user_address> --rpc-url <rpc_url>
```

## 许可证

MIT License

## 贡献

欢迎提交 Issue 和 Pull Request 来改进这个项目。

## 联系方式

如有问题或建议，请通过以下方式联系：
- GitHub Issues
- Email: [your-email@example.com]
