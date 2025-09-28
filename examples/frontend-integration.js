// MetaNodeStake 前端集成示例
// 使用 ethers.js 与 MetaNodeStake 合约交互

const { ethers } = require('ethers');

class MetaNodeStakeClient {
    constructor(contractAddress, abi, provider, signer) {
        this.contract = new ethers.Contract(contractAddress, abi, signer);
        this.provider = provider;
        this.signer = signer;
    }

    // 获取所有质押池信息
    async getPools() {
        const poolLength = await this.contract.poolLength();
        const pools = [];

        for (let i = 0; i < poolLength; i++) {
            const poolInfo = await this.contract.poolInfo(i);
            pools.push({
                pid: i,
                stTokenAddress: poolInfo.stTokenAddress,
                poolWeight: poolInfo.poolWeight.toString(),
                stTokenAmount: ethers.utils.formatEther(poolInfo.stTokenAmount),
                minDepositAmount: ethers.utils.formatEther(poolInfo.minDepositAmount),
                unstakeLockedBlocks: poolInfo.unstakeLockedBlocks.toString(),
                lastRewardBlock: poolInfo.lastRewardBlock.toString(),
                accMetaNodePerST: poolInfo.accMetaNodePerST.toString()
            });
        }

        return pools;
    }

    // 获取用户信息
    async getUserInfo(pid, userAddress) {
        const userInfo = await this.contract.userInfo(pid, userAddress);
        const pendingRewards = await this.contract.pendingRewards(pid, userAddress);
        const requestLength = await this.contract.getUserRequestLength(pid, userAddress);

        const requests = [];
        for (let i = 0; i < requestLength; i++) {
            const request = await this.contract.getUserRequest(pid, userAddress, i);
            requests.push({
                amount: ethers.utils.formatEther(request.amount),
                unlockBlock: request.unlockBlock.toString(),
                isUnlocked: (await this.provider.getBlockNumber()) >= request.unlockBlock
            });
        }

        return {
            stAmount: ethers.utils.formatEther(userInfo.stAmount),
            finishedMetaNode: ethers.utils.formatEther(userInfo.finishedMetaNode),
            pendingMetaNode: ethers.utils.formatEther(userInfo.pendingMetaNode),
            pendingRewards: ethers.utils.formatEther(pendingRewards),
            requests: requests
        };
    }

    // 质押代币
    async stake(pid, amount, tokenAddress) {
        try {
            // 首先检查授权
            const tokenContract = new ethers.Contract(
                tokenAddress,
                ['function allowance(address,address) view returns (uint256)',
                 'function approve(address,uint256) returns (bool)'],
                this.signer
            );

            const allowance = await tokenContract.allowance(
                await this.signer.getAddress(),
                this.contract.address
            );

            const amountWei = ethers.utils.parseEther(amount.toString());

            if (allowance.lt(amountWei)) {
                console.log('Approving tokens...');
                const approveTx = await tokenContract.approve(this.contract.address, amountWei);
                await approveTx.wait();
            }

            // 执行质押
            console.log(`Staking ${amount} tokens in pool ${pid}...`);
            const tx = await this.contract.stake(pid, amountWei);
            const receipt = await tx.wait();

            console.log('Stake successful!', receipt.transactionHash);
            return receipt;
        } catch (error) {
            console.error('Stake failed:', error);
            throw error;
        }
    }

    // 解除质押
    async unstake(pid, amount) {
        try {
            const amountWei = ethers.utils.parseEther(amount.toString());
            console.log(`Unstaking ${amount} tokens from pool ${pid}...`);
            
            const tx = await this.contract.unstake(pid, amountWei);
            const receipt = await tx.wait();

            console.log('Unstake successful!', receipt.transactionHash);
            return receipt;
        } catch (error) {
            console.error('Unstake failed:', error);
            throw error;
        }
    }

    // 提取已解锁的代币
    async withdraw(pid, requestIndex) {
        try {
            console.log(`Withdrawing from pool ${pid}, request ${requestIndex}...`);
            
            const tx = await this.contract.withdraw(pid, requestIndex);
            const receipt = await tx.wait();

            console.log('Withdraw successful!', receipt.transactionHash);
            return receipt;
        } catch (error) {
            console.error('Withdraw failed:', error);
            throw error;
        }
    }

    // 领取奖励
    async claimRewards(pid) {
        try {
            console.log(`Claiming rewards from pool ${pid}...`);
            
            const tx = await this.contract.claimRewards(pid);
            const receipt = await tx.wait();

            console.log('Claim rewards successful!', receipt.transactionHash);
            return receipt;
        } catch (error) {
            console.error('Claim rewards failed:', error);
            throw error;
        }
    }

    // 紧急提取
    async emergencyWithdraw(pid) {
        try {
            console.log(`Emergency withdrawing from pool ${pid}...`);
            
            const tx = await this.contract.emergencyWithdraw(pid);
            const receipt = await tx.wait();

            console.log('Emergency withdraw successful!', receipt.transactionHash);
            return receipt;
        } catch (error) {
            console.error('Emergency withdraw failed:', error);
            throw error;
        }
    }

    // 监听事件
    setupEventListeners() {
        // 监听质押事件
        this.contract.on('Staked', (user, pid, amount, event) => {
            console.log(`User ${user} staked ${ethers.utils.formatEther(amount)} in pool ${pid}`);
        });

        // 监听解质押事件
        this.contract.on('Unstaked', (user, pid, amount, unlockBlock, event) => {
            console.log(`User ${user} unstaked ${ethers.utils.formatEther(amount)} from pool ${pid}, unlocks at block ${unlockBlock}`);
        });

        // 监听提取事件
        this.contract.on('Claimed', (user, pid, amount, event) => {
            console.log(`User ${user} withdrew ${ethers.utils.formatEther(amount)} from pool ${pid}`);
        });

        // 监听奖励领取事件
        this.contract.on('RewardsClaimed', (user, pid, amount, event) => {
            console.log(`User ${user} claimed ${ethers.utils.formatEther(amount)} rewards from pool ${pid}`);
        });

        // 监听池添加事件
        this.contract.on('PoolAdded', (pid, stToken, weight, minDeposit, lockedBlocks, event) => {
            console.log(`New pool added: ID ${pid}, Token ${stToken}, Weight ${weight}`);
        });
    }

    // 移除事件监听器
    removeEventListeners() {
        this.contract.removeAllListeners();
    }
}

// 使用示例
async function example() {
    // 配置
    const RPC_URL = 'https://mainnet.infura.io/v3/YOUR_PROJECT_ID';
    const CONTRACT_ADDRESS = '0x...'; // 部署后的合约地址
    const PRIVATE_KEY = '0x...'; // 用户私钥

    // 初始化
    const provider = new ethers.providers.JsonRpcProvider(RPC_URL);
    const wallet = new ethers.Wallet(PRIVATE_KEY, provider);
    
    // 合约 ABI (需要从编译后的合约中获取)
    const contractABI = [
        // 这里需要包含完整的合约 ABI
        // 可以通过 forge build 生成
    ];

    const client = new MetaNodeStakeClient(
        CONTRACT_ADDRESS,
        contractABI,
        provider,
        wallet
    );

    try {
        // 获取所有池信息
        const pools = await client.getPools();
        console.log('Available pools:', pools);

        // 获取用户信息
        const userAddress = await wallet.getAddress();
        const userInfo = await client.getUserInfo(0, userAddress);
        console.log('User info:', userInfo);

        // 质押示例 (假设池 0 存在)
        if (pools.length > 0) {
            await client.stake(0, '100', pools[0].stTokenAddress);
        }

        // 设置事件监听
        client.setupEventListeners();

    } catch (error) {
        console.error('Error:', error);
    }
}

// React Hook 示例
function useMetaNodeStake(contractAddress, abi) {
    const [pools, setPools] = useState([]);
    const [userInfo, setUserInfo] = useState({});
    const [loading, setLoading] = useState(false);

    const { account, library } = useWeb3React();

    const client = useMemo(() => {
        if (!account || !library) return null;
        return new MetaNodeStakeClient(
            contractAddress,
            abi,
            library,
            library.getSigner()
        );
    }, [account, library, contractAddress, abi]);

    const loadPools = useCallback(async () => {
        if (!client) return;
        
        setLoading(true);
        try {
            const poolsData = await client.getPools();
            setPools(poolsData);
        } catch (error) {
            console.error('Failed to load pools:', error);
        } finally {
            setLoading(false);
        }
    }, [client]);

    const loadUserInfo = useCallback(async (pid) => {
        if (!client || !account) return;
        
        try {
            const info = await client.getUserInfo(pid, account);
            setUserInfo(prev => ({ ...prev, [pid]: info }));
        } catch (error) {
            console.error('Failed to load user info:', error);
        }
    }, [client, account]);

    const stake = useCallback(async (pid, amount, tokenAddress) => {
        if (!client) throw new Error('Client not initialized');
        return await client.stake(pid, amount, tokenAddress);
    }, [client]);

    const unstake = useCallback(async (pid, amount) => {
        if (!client) throw new Error('Client not initialized');
        return await client.unstake(pid, amount);
    }, [client]);

    const claimRewards = useCallback(async (pid) => {
        if (!client) throw new Error('Client not initialized');
        return await client.claimRewards(pid);
    }, [client]);

    useEffect(() => {
        loadPools();
    }, [loadPools]);

    return {
        pools,
        userInfo,
        loading,
        loadPools,
        loadUserInfo,
        stake,
        unstake,
        claimRewards
    };
}

module.exports = {
    MetaNodeStakeClient,
    useMetaNodeStake
};
