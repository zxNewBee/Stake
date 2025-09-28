// SPDX-License-Identifier: MIT
pragma solidity ^0.8.13;

import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/access/AccessControl.sol";
import "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import "@openzeppelin/contracts/utils/Pausable.sol";
import "@openzeppelin/contracts/proxy/utils/Initializable.sol";

/**
 * @title MetaNodeStake
 * @dev 基于区块链的质押系统，支持多种代币的质押，并基于用户质押的代币数量和时间长度分配 MetaNode 代币作为奖励
 */
contract MetaNodeStake is
    AccessControl,
    ReentrancyGuard,
    Pausable,
    Initializable
{
    // 角色定义
    bytes32 public constant ADMIN_ROLE = keccak256("ADMIN_ROLE");
    bytes32 public constant UPGRADER_ROLE = keccak256("UPGRADER_ROLE");

    // 操作暂停状态
    bool public stakePaused;
    bool public unstakePaused;
    bool public claimPaused;

    // MetaNode 代币地址
    IERC20 public metaNodeToken;

    // 质押池结构
    struct PoolInfo {
        IERC20 stTokenAddress; // 质押代币地址
        uint256 poolWeight; // 质押池权重
        uint256 lastRewardBlock; // 最后一次计算奖励的区块号
        uint256 accMetaNodePerST; // 每个质押代币累积的 MetaNode 数量
        uint256 stTokenAmount; // 池中的总质押代币量
        uint256 minDepositAmount; // 最小质押金额
        uint256 unstakeLockedBlocks; // 解除质押的锁定区块数
    }

    // 用户质押信息结构
    struct UserInfo {
        uint256 stAmount; // 用户质押的代币数量
        uint256 finishedMetaNode; // 已分配的 MetaNode 数量
        uint256 pendingMetaNode; // 待领取的 MetaNode 数量
        UnstakeRequest[] requests; // 解质押请求列表
        uint256 totalUnstakingAmount; // 总解质押金额（包括未解锁的）
    }

    // 解质押请求结构
    struct UnstakeRequest {
        uint256 amount; // 解质押数量
        uint256 unlockBlock; // 解锁区块
    }

    // 状态变量
    PoolInfo[] public poolInfo; // 质押池信息数组
    mapping(uint256 => mapping(address => UserInfo)) public userInfo; // 用户信息映射

    // 全局变量
    uint256 public totalWeight; // 总权重
    uint256 public metaNodePerBlock; // 每个区块的 MetaNode 奖励

    // 事件定义
    event PoolAdded(
        uint256 indexed pid,
        address stToken,
        uint256 weight,
        uint256 minDeposit,
        uint256 lockedBlocks
    );
    event PoolUpdated(
        uint256 indexed pid,
        uint256 weight,
        uint256 minDeposit,
        uint256 lockedBlocks
    );
    event Staked(address indexed user, uint256 indexed pid, uint256 amount);
    event Unstaked(
        address indexed user,
        uint256 indexed pid,
        uint256 amount,
        uint256 unlockBlock
    );
    event Claimed(address indexed user, uint256 indexed pid, uint256 amount);
    event RewardsClaimed(
        address indexed user,
        uint256 indexed pid,
        uint256 amount
    );
    event EmergencyWithdraw(
        address indexed user,
        uint256 indexed pid,
        uint256 amount
    );
    event MetaNodePerBlockUpdated(uint256 oldAmount, uint256 newAmount);
    event PauseStatusUpdated(string operation, bool status);

    // 错误定义
    error InvalidPool();
    error InsufficientAmount();
    error InsufficientBalance();
    error InvalidAddress();
    error InvalidWeight();
    error PoolAlreadyExists();
    error NoRewardsToClaim();
    error RequestNotReady();
    error InvalidRequestIndex();
    error TransferFailed();
    error Unauthorized();

    /**
     * @dev 初始化合约
     * @param _metaNodeToken MetaNode 代币地址
     * @param _admin 管理员地址
     */
    function initialize(
        address _metaNodeToken,
        address _admin
    ) external initializer {
        if (_metaNodeToken == address(0) || _admin == address(0)) {
            revert InvalidAddress();
        }

        metaNodeToken = IERC20(_metaNodeToken);

        // 设置角色
        _grantRole(DEFAULT_ADMIN_ROLE, _admin);
        _grantRole(ADMIN_ROLE, _admin);
        _grantRole(UPGRADER_ROLE, _admin);

        // 初始化 MetaNode 奖励率（每个区块 1 个 MetaNode）
        metaNodePerBlock = 1 ether;
    }

    /**
     * @dev 添加新的质押池
     * @param _stTokenAddress 质押代币地址
     * @param _poolWeight 池权重
     * @param _minDepositAmount 最小质押金额
     * @param _unstakeLockedBlocks 解除质押锁定区块数
     */
    function addPool(
        address _stTokenAddress,
        uint256 _poolWeight,
        uint256 _minDepositAmount,
        uint256 _unstakeLockedBlocks
    ) external onlyRole(ADMIN_ROLE) {
        if (_stTokenAddress == address(0)) {
            revert InvalidAddress();
        }
        if (_poolWeight == 0) {
            revert InvalidWeight();
        }

        // 检查是否已存在相同的代币池
        for (uint256 i = 0; i < poolInfo.length; i++) {
            if (address(poolInfo[i].stTokenAddress) == _stTokenAddress) {
                revert PoolAlreadyExists();
            }
        }

        poolInfo.push(
            PoolInfo({
                stTokenAddress: IERC20(_stTokenAddress),
                poolWeight: _poolWeight,
                lastRewardBlock: block.number,
                accMetaNodePerST: 0,
                stTokenAmount: 0,
                minDepositAmount: _minDepositAmount,
                unstakeLockedBlocks: _unstakeLockedBlocks
            })
        );

        totalWeight += _poolWeight;

        emit PoolAdded(
            poolInfo.length - 1,
            _stTokenAddress,
            _poolWeight,
            _minDepositAmount,
            _unstakeLockedBlocks
        );
    }

    /**
     * @dev 更新质押池配置
     * @param _pid 池 ID
     * @param _poolWeight 新的池权重
     * @param _minDepositAmount 新的最小质押金额
     * @param _unstakeLockedBlocks 新的解除质押锁定区块数
     */
    function updatePool(
        uint256 _pid,
        uint256 _poolWeight,
        uint256 _minDepositAmount,
        uint256 _unstakeLockedBlocks
    ) external onlyRole(ADMIN_ROLE) {
        if (_pid >= poolInfo.length) {
            revert InvalidPool();
        }
        if (_poolWeight == 0) {
            revert InvalidWeight();
        }

        PoolInfo storage pool = poolInfo[_pid];

        // 更新总权重
        totalWeight = totalWeight - pool.poolWeight + _poolWeight;

        // 更新池配置
        pool.poolWeight = _poolWeight;
        pool.minDepositAmount = _minDepositAmount;
        pool.unstakeLockedBlocks = _unstakeLockedBlocks;

        emit PoolUpdated(
            _pid,
            _poolWeight,
            _minDepositAmount,
            _unstakeLockedBlocks
        );
    }

    /**
     * @dev 质押代币
     * @param _pid 池 ID
     * @param _amount 质押数量
     */
    function stake(
        uint256 _pid,
        uint256 _amount
    ) external nonReentrant whenNotPaused {
        if (stakePaused) {
            revert("Staking is paused");
        }
        if (_pid >= poolInfo.length) {
            revert InvalidPool();
        }
        if (_amount == 0) {
            revert InsufficientAmount();
        }

        PoolInfo storage pool = poolInfo[_pid];
        UserInfo storage user = userInfo[_pid][msg.sender];

        if (_amount < pool.minDepositAmount) {
            revert InsufficientAmount();
        }

        // 更新池奖励
        updatePool(_pid);

        // 处理待领取奖励
        if (user.stAmount > 0) {
            uint256 pending = ((user.stAmount * pool.accMetaNodePerST) / 1e18) -
                user.finishedMetaNode;
            if (pending > 0) {
                user.pendingMetaNode += pending;
            }
        }

        // 转移代币
        if (
            !pool.stTokenAddress.transferFrom(
                msg.sender,
                address(this),
                _amount
            )
        ) {
            revert TransferFailed();
        }

        // 更新用户信息
        user.stAmount += _amount;
        user.finishedMetaNode = (user.stAmount * pool.accMetaNodePerST) / 1e18;

        // 更新池信息
        pool.stTokenAmount += _amount;

        emit Staked(msg.sender, _pid, _amount);
    }

    /**
     * @dev 解除质押
     * @param _pid 池 ID
     * @param _amount 解除质押数量
     */
    function unstake(
        uint256 _pid,
        uint256 _amount
    ) external nonReentrant whenNotPaused {
        if (unstakePaused) {
            revert("Unstaking is paused");
        }
        if (_pid >= poolInfo.length) {
            revert InvalidPool();
        }
        if (_amount == 0) {
            revert InsufficientAmount();
        }

        PoolInfo storage pool = poolInfo[_pid];
        UserInfo storage user = userInfo[_pid][msg.sender];

        // 检查可用质押金额（总质押 - 已解质押）
        uint256 availableAmount = user.stAmount - user.totalUnstakingAmount;
        if (_amount > availableAmount) {
            revert InsufficientBalance();
        }

        // 更新池奖励
        updatePool(_pid);

        // 处理待领取奖励
        if (user.stAmount > 0) {
            uint256 pending = ((user.stAmount * pool.accMetaNodePerST) / 1e18) -
                user.finishedMetaNode;
            if (pending > 0) {
                user.pendingMetaNode += pending;
            }
        }

        // 更新用户信息 - 不立即扣除质押金额，而是记录解质押请求
        user.totalUnstakingAmount += _amount;
        user.finishedMetaNode = (user.stAmount * pool.accMetaNodePerST) / 1e18;

        // 创建解质押请求
        uint256 unlockBlock = block.number + pool.unstakeLockedBlocks;
        user.requests.push(
            UnstakeRequest({amount: _amount, unlockBlock: unlockBlock})
        );

        emit Unstaked(msg.sender, _pid, _amount, unlockBlock);
    }

    /**
     * @dev 提取已解锁的代币
     * @param _pid 池 ID
     * @param _requestIndex 请求索引
     */
    function withdraw(
        uint256 _pid,
        uint256 _requestIndex
    ) external nonReentrant {
        if (_pid >= poolInfo.length) {
            revert InvalidPool();
        }

        UserInfo storage user = userInfo[_pid][msg.sender];

        if (_requestIndex >= user.requests.length) {
            revert InvalidRequestIndex();
        }

        UnstakeRequest storage request = user.requests[_requestIndex];

        if (block.number < request.unlockBlock) {
            revert RequestNotReady();
        }

        uint256 amount = request.amount;

        // 更新用户信息
        user.totalUnstakingAmount -= amount;
        user.stAmount -= amount;

        // 更新池信息
        poolInfo[_pid].stTokenAmount -= amount;

        // 移除请求
        user.requests[_requestIndex] = user.requests[user.requests.length - 1];
        user.requests.pop();

        // 转移代币
        if (!poolInfo[_pid].stTokenAddress.transfer(msg.sender, amount)) {
            revert TransferFailed();
        }

        emit Claimed(msg.sender, _pid, amount);
    }
    
    /**
     * @dev 批量提取已解锁的代币
     * @param _pid 池 ID
     */
    function batchWithdraw(uint256 _pid) external nonReentrant {
        if (_pid >= poolInfo.length) {
            revert InvalidPool();
        }
        
        UserInfo storage user = userInfo[_pid][msg.sender];
        uint256 totalAmount = 0;
        uint256 processedCount = 0;
        
        // 从后往前遍历，避免索引问题
        for (int256 i = int256(user.requests.length) - 1; i >= 0; i--) {
            uint256 index = uint256(i);
            UnstakeRequest storage request = user.requests[index];
            
            if (block.number >= request.unlockBlock) {
                totalAmount += request.amount;
                
                // 移除请求
                user.requests[index] = user.requests[user.requests.length - 1];
                user.requests.pop();
                processedCount++;
            }
        }
        
        if (totalAmount == 0) {
            revert NoRewardsToClaim();
        }
        
        // 更新用户信息
        user.totalUnstakingAmount -= totalAmount;
        user.stAmount -= totalAmount;
        
        // 更新池信息
        poolInfo[_pid].stTokenAmount -= totalAmount;
        
        // 转移代币
        if (!poolInfo[_pid].stTokenAddress.transfer(msg.sender, totalAmount)) {
            revert TransferFailed();
        }
        
        emit Claimed(msg.sender, _pid, totalAmount);
    }
    
    /**
     * @dev 领取奖励
     * @param _pid 池 ID
     */
    function claimRewards(uint256 _pid) external nonReentrant whenNotPaused {
        if (claimPaused) {
            revert("Claiming is paused");
        }
        if (_pid >= poolInfo.length) {
            revert InvalidPool();
        }

        PoolInfo storage pool = poolInfo[_pid];
        UserInfo storage user = userInfo[_pid][msg.sender];

        // 更新池奖励
        updatePool(_pid);

        // 计算待领取奖励
        uint256 pending = 0;
        if (user.stAmount > 0) {
            pending =
                ((user.stAmount * pool.accMetaNodePerST) / 1e18) -
                user.finishedMetaNode;
        }

        if (pending > 0) {
            user.pendingMetaNode += pending;
            user.finishedMetaNode =
                (user.stAmount * pool.accMetaNodePerST) /
                1e18;
        }

        if (user.pendingMetaNode == 0) {
            revert NoRewardsToClaim();
        }

        uint256 rewardAmount = user.pendingMetaNode;
        user.pendingMetaNode = 0;

        // 转移 MetaNode 代币
        if (!metaNodeToken.transfer(msg.sender, rewardAmount)) {
            revert TransferFailed();
        }

        emit RewardsClaimed(msg.sender, _pid, rewardAmount);
    }

    /**
     * @dev 紧急提取（不领取奖励）
     * @param _pid 池 ID
     */
    function emergencyWithdraw(uint256 _pid) external nonReentrant {
        if (_pid >= poolInfo.length) {
            revert InvalidPool();
        }

        PoolInfo storage pool = poolInfo[_pid];
        UserInfo storage user = userInfo[_pid][msg.sender];

        uint256 amount = user.stAmount;
        user.stAmount = 0;
        user.finishedMetaNode = 0;
        user.pendingMetaNode = 0;

        // 清空所有解质押请求
        delete user.requests;

        // 更新池信息
        pool.stTokenAmount -= amount;

        // 转移代币
        if (!pool.stTokenAddress.transfer(msg.sender, amount)) {
            revert TransferFailed();
        }

        emit EmergencyWithdraw(msg.sender, _pid, amount);
    }

    /**
     * @dev 更新池奖励
     * @param _pid 池 ID
     */
    function updatePool(uint256 _pid) public {
        if (_pid >= poolInfo.length) {
            revert InvalidPool();
        }

        PoolInfo storage pool = poolInfo[_pid];

        if (block.number <= pool.lastRewardBlock) {
            return;
        }

        if (pool.stTokenAmount == 0) {
            pool.lastRewardBlock = block.number;
            return;
        }

        uint256 multiplier = block.number - pool.lastRewardBlock;
        uint256 metaNodeReward = (multiplier *
            metaNodePerBlock *
            pool.poolWeight) / totalWeight;

        pool.accMetaNodePerST += (metaNodeReward * 1e18) / pool.stTokenAmount;
        pool.lastRewardBlock = block.number;
    }

    /**
     * @dev 设置每个区块的 MetaNode 奖励
     * @param _metaNodePerBlock 新的奖励率
     */
    function setMetaNodePerBlock(
        uint256 _metaNodePerBlock
    ) external onlyRole(ADMIN_ROLE) {
        uint256 oldAmount = metaNodePerBlock;
        metaNodePerBlock = _metaNodePerBlock;
        emit MetaNodePerBlockUpdated(oldAmount, _metaNodePerBlock);
    }

    /**
     * @dev 设置操作暂停状态
     * @param _stakePaused 质押暂停状态
     * @param _unstakePaused 解质押暂停状态
     * @param _claimPaused 领取暂停状态
     */
    function setPauseStatus(
        bool _stakePaused,
        bool _unstakePaused,
        bool _claimPaused
    ) external onlyRole(ADMIN_ROLE) {
        stakePaused = _stakePaused;
        unstakePaused = _unstakePaused;
        claimPaused = _claimPaused;

        emit PauseStatusUpdated("stake", _stakePaused);
        emit PauseStatusUpdated("unstake", _unstakePaused);
        emit PauseStatusUpdated("claim", _claimPaused);
    }

    /**
     * @dev 获取池数量
     */
    function poolLength() external view returns (uint256) {
        return poolInfo.length;
    }

    /**
     * @dev 获取用户解质押请求数量
     * @param _pid 池 ID
     * @param _user 用户地址
     */
    function getUserRequestLength(
        uint256 _pid,
        address _user
    ) external view returns (uint256) {
        return userInfo[_pid][_user].requests.length;
    }

    /**
     * @dev 获取用户解质押请求
     * @param _pid 池 ID
     * @param _user 用户地址
     * @param _index 请求索引
     */
    function getUserRequest(
        uint256 _pid,
        address _user,
        uint256 _index
    ) external view returns (UnstakeRequest memory) {
        return userInfo[_pid][_user].requests[_index];
    }

    /**
     * @dev 获取用户待领取奖励
     * @param _pid 池 ID
     * @param _user 用户地址
     */
    function pendingRewards(
        uint256 _pid,
        address _user
    ) external view returns (uint256) {
        if (_pid >= poolInfo.length) {
            return 0;
        }

        PoolInfo storage pool = poolInfo[_pid];
        UserInfo storage user = userInfo[_pid][_user];

        uint256 accMetaNodePerST = pool.accMetaNodePerST;
        uint256 stTokenSupply = pool.stTokenAmount;

        if (block.number > pool.lastRewardBlock && stTokenSupply != 0) {
            uint256 multiplier = block.number - pool.lastRewardBlock;
            uint256 metaNodeReward = (multiplier *
                metaNodePerBlock *
                pool.poolWeight) / totalWeight;
            accMetaNodePerST += (metaNodeReward * 1e18) / stTokenSupply;
        }

        uint256 pending = 0;
        if (user.stAmount > 0) {
            pending =
                ((user.stAmount * accMetaNodePerST) / 1e18) -
                user.finishedMetaNode;
        }

        return user.pendingMetaNode + pending;
    }
    
    /**
     * @dev 获取用户所有解质押请求
     * @param _pid 池 ID
     * @param _user 用户地址
     */
    function getUserAllRequests(uint256 _pid, address _user) external view returns (UnstakeRequest[] memory) {
        return userInfo[_pid][_user].requests;
    }
    
    /**
     * @dev 获取用户可提取的代币数量
     * @param _pid 池 ID
     * @param _user 用户地址
     */
    function getWithdrawableAmount(uint256 _pid, address _user) external view returns (uint256) {
        if (_pid >= poolInfo.length) {
            return 0;
        }
        
        UserInfo storage user = userInfo[_pid][_user];
        uint256 totalAmount = 0;
        
        for (uint256 i = 0; i < user.requests.length; i++) {
            UnstakeRequest storage request = user.requests[i];
            if (block.number >= request.unlockBlock) {
                totalAmount += request.amount;
            }
        }
        
        return totalAmount;
    }
    
    /**
     * @dev 获取用户有效质押金额（总质押 - 解质押中）
     * @param _pid 池 ID
     * @param _user 用户地址
     */
    function getEffectiveStakeAmount(uint256 _pid, address _user) external view returns (uint256) {
        if (_pid >= poolInfo.length) {
            return 0;
        }
        
        UserInfo storage user = userInfo[_pid][_user];
        return user.stAmount - user.totalUnstakingAmount;
    }
}
