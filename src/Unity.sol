// SPDX-License-Identifier: MIT
pragma solidity 0.8.22;

import {ERC20, IERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {Unirx} from "./UnirxToken.sol";
import {Pausable} from "@openzeppelin/contracts/utils/Pausable.sol";

contract Unity is ERC20, Ownable, Pausable {
    using SafeERC20 for IERC20;

    // =============================================================
    //                            EVENTS
    // =============================================================

    event SwapOpened(uint256 time);
    event Swap(bool isUnityToUSDT, address caller, address receiver, uint256 inputAmount, uint256 outputAmount);
    event Register(address indexed user, address indexed referrer, uint256 amount, string username, PlanType plan);
    event UpgradePlan(address indexed user, uint256 amount, PlanType plan);
    event AddLiquidity(address provider, uint256 amount);
    event WithdrawUnity(address indexed user, uint256 amount);
    event RewardClaimed(address indexed user, uint256 amount);

    // =============================================================
    //                            ENUMS & STRUCTS
    // =============================================================

    /// @notice Structure to store lock information.
    struct Lock {
        uint256 amount;
        uint256 releaseTime;
    }

    /// @notice Enum to identify the plan type in function calls.
    enum PlanType {
        UNITY,
        UNIRX,
        STAKE
    }

    /// @notice Structure to store details for each specific plan a user is in.
    struct PlanInfo {
        bool isActive;
        uint256 entryAmount;
        uint256 unlockedLevels;
        uint256 totalReward;
        uint256 credit;
    }

    /// @notice Structure to store user details.
    /// @dev This struct now supports participation in multiple plans simultaneously.
    struct User {
        address userAddress;
        string username;
        address referrer;
        string referrerUsername;
        address firstDirect;
        uint256 registrationTime;
        uint256 firstDirectLockAmount;
        uint256 directs;
        address[] directsAddresses;
        PlanInfo unityPlan;
        PlanInfo unirxPlan;
        PlanInfo stakePlan;
    }

    struct Stake {
        uint256 amount; // USDT staked
        uint256 startTimestamp; // when stake began
        uint256 lastClaim; // when stake began
        uint256 rewardClaimed; // cumulative rewards already withdrawn
    }

    // =============================================================
    //                         STATE VARIABLES
    // =============================================================

    IERC20 public immutable usdt;
    Unirx public immutable unirxToken;

    uint256 public constant LOCK_DURATION = 365 days;
    uint256 public constant TRANSFER_FEE = 1;
    uint256 public constant BUY_FEE = 5;
    uint256 public constant SELL_FEE = 2;
    uint256 public constant REGISTRATION_FEE = 5; // Registration fee percentage
    uint256 public constant DIVIDE = 100;
    bool public swapOpenForAll;

    uint256 public constant PRICE_DECIMALS = 1e18;
    uint256 public usdtLiquidity;

    uint256 public LEVEL1_ENTRANCE = 1e6;
    uint256 private constant LEVEL2_ENTRANCE = 50e6;
    uint256 private constant LEVEL3_ENTRANCE = 150e6;
    uint256 private constant LEVEL4_ENTRANCE = 500e6;

    uint256 public LEVEL1_ENTRANCE_STAKE = 50e6;
    uint256 private constant LEVEL2_ENTRANCE_STAKE = 500e6;
    uint256 private constant LEVEL3_ENTRANCE_STAKE = 1000e6;
    uint256 private constant LEVEL4_ENTRANCE_STAKE = 5000e6;
    uint256 private constant LEVEL5_ENTRANCE_STAKE = 10000e6;

    uint256 public constant MONTH_SECONDS = 29 days;
    uint256 public constant MAX_REWARD_BP = 20000;
    uint256 public rewardRateBP = 1000;

    uint256[4] private levelThresholds = [5, 7, 10, 20];
    uint256[5] private levelThresholdsStake = [2, 5, 10, 15, 20];

    uint256[20] private rewardPercentages = [10, 10, 10, 5, 5, 5, 5, 5, 3, 2, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1];

    uint256[5] private stakeRewards = [3, 5, 6, 7, 10];
    address[] private stakers;

    address[] internal userAddresses;
    uint256 public immutable startingDate;
    uint256 public totalUsers;

    address public supportiveWallet;
    address public feeWallet;
    bool public claimOpen;

    mapping(address => Lock[]) public locks;
    mapping(address => User) public userInfo;
    mapping(string => address) public usernameToAddressMapping;
    mapping(address => Stake[]) internal userStakes;
    mapping(address => uint256) public stakerEarnings;
    mapping(address => mapping(uint8 => uint256)) public _pending;
    mapping(address => uint256) public yieldSoFar;

    // =============================================================
    //                           MODIFIERS
    // =============================================================

    modifier validateSwap(address receiver) {
        _validateAddress(receiver);
        _ensureSwapOpen();
        _;
    }

    modifier validateRegistration(
        address _user,
        address _referrer,
        uint256 registrationAmount,
        string memory username,
        PlanType plan
    ) {
        _validateAddress(_user);

        // Entrance fee validation
        if (plan == PlanType.STAKE) {
            require(registrationAmount >= LEVEL1_ENTRANCE_STAKE, "Cannot stake less than level 1 entrance");
            require(!paused(), "EnforcedPause");
        } else {
            require(registrationAmount >= LEVEL1_ENTRANCE, "Insufficient Amount");
        }

        bool newUser = userInfo[_user].userAddress == address(0);
        if (newUser) {
            // Referrer must exist
            require(userInfo[_referrer].userAddress != address(0), "Referrer Does Not Exist");

            require(usernameToAddressMapping[username] == address(0), "Username Already Exists");
        }

        // Check if user is already in the selected plan
        if (plan == PlanType.UNITY) {
            require(!userInfo[_user].unityPlan.isActive, "User already in UNITY plan");
        } else if (plan == PlanType.UNIRX) {
            require(!userInfo[_user].unirxPlan.isActive, "User already in UNIRX plan");
        } else {
            require(!userInfo[_user].stakePlan.isActive, "User already in STAKE plan");
        }
        _;
    }

    // =============================================================
    //                         CONSTRUCTOR
    // =============================================================

    constructor(address _initialOwner, address _usdtAddress, address _supportiveWallet, address _feeWallet)
        ERC20("Unity", "UNITY")
        Ownable(_initialOwner)
    {
        usdt = IERC20(_usdtAddress);
        unirxToken = new Unirx();
        supportiveWallet = _supportiveWallet;
        feeWallet = _feeWallet;

        userInfo[_initialOwner] = User({
            userAddress: _initialOwner,
            username: "Unity",
            referrer: address(0),
            referrerUsername: "",
            firstDirect: address(0),
            registrationTime: block.timestamp,
            firstDirectLockAmount: 0,
            directs: 0,
            directsAddresses: new address[](0),
            unityPlan: PlanInfo({isActive: true, entryAmount: 50000e6, unlockedLevels: 20, totalReward: 0, credit: 0}),
            unirxPlan: PlanInfo({isActive: true, entryAmount: 1000e6, unlockedLevels: 20, totalReward: 0, credit: 0}),
            stakePlan: PlanInfo({isActive: true, entryAmount: 5000e6, unlockedLevels: 20, totalReward: 0, credit: 0})
        });
        usernameToAddressMapping["Unity"] = _initialOwner;
        startingDate = block.timestamp;
        totalUsers++;
        userAddresses.push(_initialOwner);
        _mintUnityEquivalent(_initialOwner, 50000e6, price());
        _mintUnirxTokens(_initialOwner, 1000e6);
        _mint(_initialOwner, 500_000e18);
    }

    // =============================================================
    //                      SWAP FUNCTIONALITY
    // =============================================================

    /// @notice Adds liquidity to the contract by transferring usdt.
    function addLiquidity(uint256 amount) external {
        usdt.safeTransferFrom(msg.sender, address(this), amount);
        usdtLiquidity += amount;

        emit AddLiquidity(msg.sender, amount);
    }

    /// @notice Allows the owner to open swap for all users.
    function openSwap() external onlyOwner {
        require(!swapOpenForAll, "Already open");
        swapOpenForAll = true;
        emit SwapOpened(block.timestamp);
    }

    /// @notice Pauses the staking system
    function pauseStake() external onlyOwner whenNotPaused {
        _pause();
    }

    /// @notice Unpauses the staking system
    function unpauseStake() external onlyOwner whenPaused {
        _unpause();
    }

    /// @notice Changes level1 entrance
    function changeLevel1Entrance(uint256 newEntrance) external onlyOwner {
        LEVEL1_ENTRANCE = newEntrance;
    }

    /// @notice Changes level1 entrance stake
    function changeLevel1EntranceStake(uint256 newEntrance) external onlyOwner {
        LEVEL1_ENTRANCE_STAKE = newEntrance;
    }

    /// @notice Changes stake wallet
    function changeStakeWallet(address newStakeWallet) external onlyOwner {
        supportiveWallet = newStakeWallet;
    }
    /// @notice Changes stake wallet

    function changeFeeWallet(address newFeeWallet) external onlyOwner {
        feeWallet = newFeeWallet;
    }

    /// @notice Main swap function: swaps between Unity tokens and usdt.
    /// @param receiver The address receiving the swapped tokens.
    /// @param isUnitytoUSDT If true, swaps Unity for usdt; otherwise swaps usdt for Unity.
    /// @param inputAmount The amount of tokens to swap.
    function swap(address receiver, bool isUnitytoUSDT, uint256 inputAmount) external validateSwap(receiver) {
        if (isUnitytoUSDT) {
            _swapUnityForUSDT(receiver, inputAmount);
        } else {
            _swapUSDTForUnity(receiver, inputAmount);
        }
    }

    /// @notice Internal function to swap Unity tokens for usdt.
    function _swapUnityForUSDT(address receiver, uint256 unityAmount) internal {
        uint256 usdtAmount = (unityAmount * price()) / PRICE_DECIMALS / 1e12;
        uint256 fee = _calculateSwapFee(usdtAmount, false);
        require(usdtAmount > fee, "Invalid output. Increase input amount");
        _burn(msg.sender, unityAmount);
        uint256 amountToTransfer = usdtAmount - fee;
        usdt.safeTransfer(receiver, amountToTransfer);
        usdtLiquidity -= amountToTransfer;

        emit Swap(true, msg.sender, receiver, unityAmount, usdtAmount);
    }

    /// @notice Internal function to swap usdt for Unity tokens.
    function _swapUSDTForUnity(address receiver, uint256 usdtAmount) internal {
        uint256 unityAmount = (usdtAmount * PRICE_DECIMALS) / price();
        uint256 fee = _calculateSwapFee(usdtAmount, true);
        require(unityAmount > 0, "Invalid output. Increase input amount");
        _mint(receiver, unityAmount);
        uint256 amountToTransfer = usdtAmount + fee;
        usdt.safeTransferFrom(msg.sender, address(this), amountToTransfer);
        usdtLiquidity += amountToTransfer;
        emit Swap(false, msg.sender, receiver, usdtAmount, unityAmount);
    }

    /// @notice Calculates the fee for a swap.
    function _calculateSwapFee(uint256 amount, bool isBuy) internal pure returns (uint256) {
        return isBuy ? (amount * BUY_FEE) / DIVIDE : (amount * SELL_FEE) / DIVIDE;
    }

    /// @notice Calculates the current Unity price.
    function price() public view returns (uint256) {
        if (totalSupply() == 0) {
            return PRICE_DECIMALS / 10000;
        }
        return (usdtLiquidity * PRICE_DECIMALS * 1e12) / totalSupply();
    }

    // =============================================================
    //                      LOCK & BALANCE UTILS
    // =============================================================

    /// @notice Returns the locked amount for an account.
    function lockedAmount(address account) public view returns (uint256 locked) {
        Lock[] storage userLocks = locks[account];
        for (uint256 i = 0; i < userLocks.length; i++) {
            if (block.timestamp < userLocks[i].releaseTime) {
                locked += userLocks[i].amount;
            }
        }
    }

    /// @notice Returns the total amount of Unity that are unlocked (i.e. expired) for an account.
    function unlockedAmount(address account) public view returns (uint256 unlocked) {
        Lock[] storage userLocks = locks[account];
        for (uint256 i = 0; i < userLocks.length; i++) {
            if (block.timestamp >= userLocks[i].releaseTime) {
                unlocked += userLocks[i].amount;
            }
        }
    }

    /// @notice Updates and removes expired locks for an account.
    function _updateLocks(address account) internal {
        Lock[] storage userLocks = locks[account];
        uint256 i = 0;
        while (i < userLocks.length) {
            if (block.timestamp >= userLocks[i].releaseTime) {
                userLocks[i] = userLocks[userLocks.length - 1];
                userLocks.pop();
            } else {
                i++;
            }
        }
    }

    // =============================================================
    //                  OVERRIDDEN TRANSFER LOGIC
    // =============================================================

    /// @notice Overrides ERC20 _update to enforce lock checks and fee charging.
    function _update(address from, address to, uint256 value) internal virtual override {
        if (from != address(0) && to != address(0) && from != address(this)) {
            uint256 fee = (value * TRANSFER_FEE) / DIVIDE;
            _burn(from, fee);
        }
        super._update(from, to, value);
    }

    // =============================================================
    //                   REFERRAL & REGISTRATION
    // =============================================================

    /**
     * @notice Registers a user for a specific plan or adds a new plan to an existing user.
     * @param _user The address of the new user.
     * @param _referrer The address of the referrer.
     * @param registrationAmount The amount of USDT for registration.
     * @param username The desired username (only used if the user is new).
     * @param plan The plan to register for (UNITY, UNIRX, or STAKE).
     */
    function register(
        address _user,
        address _referrer,
        uint256 registrationAmount,
        string memory username,
        PlanType plan
    ) external validateRegistration(_user, _referrer, registrationAmount, username, plan) {
        bool isNewUser = (userInfo[_user].userAddress == address(0));
        User storage user = userInfo[_user];
        if (!isNewUser) _referrer = user.referrer;

        // Handle payment and reward distribution based on the plan
        if (plan == PlanType.UNITY) {
            uint256 priceBeforeAction = price();
            uint256 fee = (registrationAmount * REGISTRATION_FEE) / 100;
            uint256 amountToTransfer = registrationAmount + fee;
            usdtLiquidity += fee;
            usdt.safeTransferFrom(msg.sender, address(this), amountToTransfer);

            if (userInfo[_referrer].firstDirect == address(0) || userInfo[_referrer].firstDirect == _user) {
                userInfo[_referrer].firstDirect = _user;
                _handleFirstReferralAction(_referrer, registrationAmount, plan);
            } else {
                _distributeRewards(_user, _referrer, registrationAmount, plan);
            }
            _mintUnityEquivalent(_user, registrationAmount, priceBeforeAction);
            user.unityPlan.isActive = true;
            user.unityPlan.entryAmount = registrationAmount;
        } else if (plan == PlanType.UNIRX) {
            usdt.safeTransferFrom(msg.sender, address(this), registrationAmount);
            if (userInfo[_referrer].firstDirect == address(0) || userInfo[_referrer].firstDirect == _user) {
                userInfo[_referrer].firstDirect = _user;
                _handleFirstReferralAction(_referrer, registrationAmount, plan);
            } else {
                _distributeRewards(_user, _referrer, registrationAmount, plan);
            }
            _mintUnirxTokens(_user, registrationAmount);
            user.unirxPlan.isActive = true;
            user.unirxPlan.entryAmount = registrationAmount;
        } else {
            // PlanType.STAKE
            uint256 amountToDistribute = (registrationAmount * 25) / 100;
            usdt.safeTransferFrom(msg.sender, supportiveWallet, registrationAmount - amountToDistribute);
            usdt.safeTransferFrom(msg.sender, address(this), amountToDistribute);
            _distributeRewards(msg.sender, _referrer, amountToDistribute, plan);

            if (userInfo[_referrer].directs == 0) {
                userInfo[_referrer].firstDirect = _user;
            }
            userStakes[msg.sender].push(
                Stake({
                    amount: registrationAmount,
                    startTimestamp: block.timestamp,
                    lastClaim: block.timestamp,
                    rewardClaimed: 0
                })
            );
            user.stakePlan.isActive = true;
            user.stakePlan.entryAmount = registrationAmount;
            stakers.push(_user);
        }
        uint256 pending = _pending[_user][uint8(plan)];
        if (pending > 0) {
            usdt.safeTransfer(_user, pending);
            _pending[_user][uint8(plan)] = 0;
        }

        // Initialize user struct if they are new
        if (isNewUser) {
            user.userAddress = _user;
            user.username = username;
            user.referrer = _referrer;
            user.referrerUsername = userInfo[_referrer].username;
            user.registrationTime = block.timestamp;
            usernameToAddressMapping[username] = _user;
            totalUsers++;
            userAddresses.push(_user);
            userInfo[_referrer].directsAddresses.push(_user);
            userInfo[_referrer].directs++;
        }

        userInfo[_user].unityPlan.unlockedLevels = _getUnlockedLevels(_user, PlanType.UNITY);
        userInfo[_user].unirxPlan.unlockedLevels = _getUnlockedLevels(_user, PlanType.UNIRX);
        userInfo[_user].stakePlan.unlockedLevels = _getUnlockedLevels(_user, PlanType.STAKE);

        if (plan == PlanType.UNITY) {
            userInfo[_referrer].unityPlan.unlockedLevels = _getUnlockedLevels(_referrer, PlanType.UNITY);
        } else if (plan == PlanType.UNIRX) {
            userInfo[_referrer].unirxPlan.unlockedLevels = _getUnlockedLevels(_referrer, PlanType.UNIRX);
        } else {
            userInfo[_referrer].stakePlan.unlockedLevels = _getUnlockedLevels(_referrer, PlanType.STAKE);
        }

        emit Register(_user, _referrer, registrationAmount, username, plan);
    }

    /**
     * @notice Upgrades a user's investment in a specific plan.
     * @param upgradeAmount The additional amount of USDT to invest.
     * @param planToUpgrade The plan to which the upgrade applies.
     */
    function upgradePlan(uint256 upgradeAmount, PlanType planToUpgrade) external {
        User storage user = userInfo[msg.sender];
        require(user.userAddress != address(0), "Not a user");
        require(upgradeAmount >= 10e6, "Upgrade amount must be at least $10");

        if (planToUpgrade == PlanType.UNITY) {
            require(user.unityPlan.isActive, "Not in UNITY plan");
            uint256 priceBeforeAction = price();
            user.unityPlan.entryAmount += upgradeAmount;
            _processUpgradePayment(user, upgradeAmount, priceBeforeAction, planToUpgrade);
        } else if (planToUpgrade == PlanType.UNIRX) {
            require(user.unirxPlan.isActive, "Not in UNIRX plan");
            user.unirxPlan.entryAmount += upgradeAmount;
            _processUpgradePayment(user, upgradeAmount, 0, planToUpgrade); // price not needed
        } else {
            revert("Use stakeMore() for STAKE plan upgrades");
        }

        if (planToUpgrade == PlanType.UNITY) {
            userInfo[msg.sender].unityPlan.unlockedLevels = _getUnlockedLevels(msg.sender, PlanType.UNITY);
        } else {
            userInfo[msg.sender].unirxPlan.unlockedLevels = _getUnlockedLevels(msg.sender, PlanType.UNIRX);
        }
        _processReferrerReward(user, upgradeAmount, planToUpgrade);

        emit UpgradePlan(msg.sender, upgradeAmount, planToUpgrade);
    }

    /// @notice Allows users to withdraw unlocked Unity.
    /// Unlocked Unity are those whose lock period has expired.
    function withdrawUnity() external {
        // The unlocked amount is the difference.
        uint256 amountToMint = unlockedAmount(msg.sender);
        require(amountToMint > 0, "No unlocked Unity available");
        _updateLocks(msg.sender);
        // Mint the unlocked Unity to the caller.
        _mint(msg.sender, amountToMint);

        emit WithdrawUnity(msg.sender, amountToMint);
    }

    // =============================================================
    //                           Stake
    // =============================================================

    function stakeMore(uint256 usdtAmount) external whenNotPaused {
        require(usdtAmount >= LEVEL1_ENTRANCE_STAKE, "Cannot stake less than level 1 entrance");
        User storage user = userInfo[msg.sender];
        require(user.stakePlan.isActive, "Not registered in STAKE plan");

        uint256 stakeCredit = user.stakePlan.credit;
        if (stakeCredit < usdtAmount) {
            usdt.safeTransferFrom(msg.sender, address(this), usdtAmount - stakeCredit);
            user.stakePlan.credit = 0;
        } else {
            user.stakePlan.credit -= usdtAmount;
        }
        uint256 amountToDistribute = (usdtAmount * 25) / 100;
        usdt.safeTransfer(supportiveWallet, usdtAmount - amountToDistribute);

        user.stakePlan.entryAmount += usdtAmount;
        user.stakePlan.unlockedLevels = _getUnlockedLevels(msg.sender, PlanType.STAKE);

        _distributeRewards(msg.sender, user.referrer, amountToDistribute, PlanType.STAKE);

        userStakes[msg.sender].push(
            Stake({amount: usdtAmount, startTimestamp: block.timestamp, lastClaim: block.timestamp, rewardClaimed: 0})
        );
    }

    /// @notice Claim any rewards that have unlocked as of the first of the current month
    function claimRewards() external {
        require(claimOpen, "Claiming is not available yet");

        uint256 toPay;
        Stake[] storage stakes = userStakes[msg.sender];
        uint256 len = stakes.length;

        // iterate backwards so swap‐and‐pop never interferes with unvisited indices
        for (uint256 idx = len; idx > 0;) {
            unchecked {
                idx--;
            } // now idx is 0-based
            Stake storage s = stakes[idx];

            uint256 elapsed = block.timestamp - s.lastClaim;
            uint256 periods = elapsed / MONTH_SECONDS; // full months elapsed

            if (periods > 0) {
                uint256 singleReward = _calculateRewardStake(s.amount);
                uint256 reward = singleReward * periods;
                toPay += reward;
                s.rewardClaimed += reward;

                // bump forward by exactly that many months
                s.lastClaim += periods * MONTH_SECONDS;
                stakerEarnings[msg.sender] += reward;

                // enforce the 2× cap
                uint256 cap = s.amount * 2;
                if (s.rewardClaimed >= cap) {
                    // subtract any excess
                    uint256 excess = s.rewardClaimed - cap;
                    toPay -= excess;

                    // remove this stake
                    userInfo[msg.sender].stakePlan.entryAmount -= s.amount;
                    stakes[idx] = stakes[stakes.length - 1];
                    stakes.pop();
                    // no need to adjust idx, since we're going backwards
                }
            }
        }

        require(toPay > 0, "Nothing to claim");

        usdt.safeTransferFrom(supportiveWallet, msg.sender, toPay);
        emit RewardClaimed(msg.sender, toPay);
    }

    function openClaim() external onlyOwner {
        require(!claimOpen, "Already open");
        claimOpen = true;
    }

    function closeClaim() external onlyOwner {
        require(claimOpen, "Already closed");
        claimOpen = false;
    }

    // =============================================================
    //                     REFERRAL HELPERS
    // =============================================================

    function _handleFirstReferralAction(address referrerAddr, uint256 amount, PlanType plan) internal {
        User storage referrer = userInfo[referrerAddr];

        if (plan == PlanType.UNITY) {
            uint256 referrerEntryAmount = userInfo[referrerAddr].unityPlan.entryAmount;

            if (!referrer.unityPlan.isActive) {
                uint256 ownerShare = amount * 10 / 100;
                usdt.safeTransfer(feeWallet, ownerShare);
                _pending[referrerAddr][uint8(plan)] += (amount - ownerShare);
                _tryActivate(referrer, plan);
            } else if (referrerEntryAmount >= amount) {
                uint256 ownerShare = amount * 10 / 100;
                usdt.safeTransfer(feeWallet, ownerShare);
                usdt.safeTransfer(referrerAddr, amount - ownerShare);
                userInfo[referrerAddr].unityPlan.totalReward += (amount - ownerShare);
            } else {
                uint256 ownerShare1 = referrerEntryAmount * 10 / 100;
                usdt.safeTransfer(referrerAddr, referrerEntryAmount - ownerShare1);
                userInfo[referrerAddr].unityPlan.totalReward += (referrerEntryAmount - ownerShare1);
                uint256 diff = (amount - referrerEntryAmount);
                uint256 ownerShare2 = diff * 10 / 100;
                usdt.safeTransfer(feeWallet, ownerShare1 + ownerShare2);
                userInfo[referrerAddr].firstDirectLockAmount += (diff - ownerShare2);
            }
        } else {
            uint256 referrerEntryAmount = userInfo[referrerAddr].unirxPlan.entryAmount;
            if (!referrer.unirxPlan.isActive) {
                uint256 ownerShare = amount * 30 / 100;
                usdt.safeTransfer(feeWallet, ownerShare);
                _pending[referrerAddr][uint8(plan)] += (amount - ownerShare);
                _tryActivate(referrer, plan);
            } else if (referrerEntryAmount >= amount) {
                uint256 ownerShare = amount * 30 / 100;
                usdt.safeTransfer(feeWallet, ownerShare);
                usdt.safeTransfer(referrerAddr, amount - ownerShare);
                userInfo[referrerAddr].unirxPlan.totalReward += (amount - ownerShare);
            } else {
                uint256 ownerShare1 = referrerEntryAmount * 30 / 100;
                usdt.safeTransfer(referrerAddr, referrerEntryAmount - ownerShare1);
                userInfo[referrerAddr].unirxPlan.totalReward += (referrerEntryAmount - ownerShare1);
                uint256 diff = (amount - referrerEntryAmount);
                uint256 ownerShare2 = diff * 30 / 100;
                usdt.safeTransfer(feeWallet, ownerShare1 + ownerShare2);
                userInfo[referrerAddr].firstDirectLockAmount += (diff - ownerShare2);
            }
        }
    }

    function _handleFirstReferralUpgrade(
        User storage user,
        address referrerAddr,
        uint256 amountToUpgrade,
        PlanType plan
    ) internal {
        if (plan == PlanType.UNITY) {
            User storage referrer = userInfo[referrerAddr];
            uint256 userEntryAmount = user.unityPlan.entryAmount;
            uint256 referrerEntryAmount = referrer.unityPlan.entryAmount;

            if (!referrer.unityPlan.isActive) {
                uint256 ownerShare = amountToUpgrade * 10 / 100;
                usdt.safeTransfer(feeWallet, ownerShare);
                _pending[referrerAddr][uint8(plan)] += amountToUpgrade - ownerShare;
                _tryActivate(referrer, plan);
            } else if (referrerEntryAmount >= userEntryAmount) {
                uint256 ownerShare = amountToUpgrade * 10 / 100;
                usdt.safeTransfer(referrer.userAddress, amountToUpgrade - ownerShare);
                usdt.safeTransfer(feeWallet, ownerShare);
                referrer.unityPlan.unlockedLevels += (amountToUpgrade - ownerShare);
            } else {
                if (userEntryAmount - amountToUpgrade >= referrerEntryAmount) {
                    uint256 ownerShare = amountToUpgrade * 10 / 100;
                    usdt.safeTransfer(feeWallet, ownerShare);
                    referrer.firstDirectLockAmount += (amountToUpgrade - ownerShare);
                } else {
                    uint256 diff = userEntryAmount - referrerEntryAmount;
                    uint256 amountToSend = amountToUpgrade - diff;
                    uint256 ownerShare1 = amountToSend * 10 / 100;
                    uint256 ownerShare2 = diff * 10 / 100;
                    usdt.safeTransfer(referrer.userAddress, amountToSend - ownerShare1);
                    usdt.safeTransfer(feeWallet, ownerShare1 + ownerShare2);
                    referrer.unityPlan.unlockedLevels += amountToSend - ownerShare1;
                    referrer.firstDirectLockAmount += (diff - ownerShare2);
                }
            }
        } else {
            User storage referrer = userInfo[referrerAddr];
            uint256 userEntryAmount = user.unirxPlan.entryAmount;
            uint256 referrerEntryAmount = referrer.unirxPlan.entryAmount;

            if (!referrer.unirxPlan.isActive) {
                uint256 ownerShare = amountToUpgrade * 30 / 100;
                usdt.safeTransfer(feeWallet, ownerShare);
                _pending[referrerAddr][uint8(plan)] += amountToUpgrade - ownerShare;
                _tryActivate(referrer, plan);
            } else if (referrerEntryAmount >= userEntryAmount) {
                uint256 ownerShare = amountToUpgrade * 30 / 100;
                usdt.safeTransfer(referrer.userAddress, amountToUpgrade - ownerShare);
                usdt.safeTransfer(feeWallet, ownerShare);
                referrer.unirxPlan.unlockedLevels += (amountToUpgrade - ownerShare);
            } else {
                if (userEntryAmount - amountToUpgrade >= referrerEntryAmount) {
                    uint256 ownerShare = amountToUpgrade * 30 / 100;
                    usdt.safeTransfer(feeWallet, ownerShare);
                    referrer.firstDirectLockAmount += (amountToUpgrade - ownerShare);
                } else {
                    uint256 diff = userEntryAmount - referrerEntryAmount;
                    uint256 amountToSend = amountToUpgrade - diff;
                    uint256 ownerShare1 = amountToSend * 30 / 100;
                    uint256 ownerShare2 = diff * 30 / 100;
                    usdt.safeTransfer(referrer.userAddress, amountToSend - ownerShare1);
                    usdt.safeTransfer(feeWallet, ownerShare1 + ownerShare2);
                    referrer.unirxPlan.unlockedLevels += amountToSend - ownerShare1;
                    referrer.firstDirectLockAmount += (diff - ownerShare2);
                }
            }
        }
    }

    function _distributeRewards(address currentUserAddr, address currentReferrerAddr, uint256 amount, PlanType plan)
        internal
    {
        uint256 totalTrasfered;
        for (uint256 i = 0; i < 20; i++) {
            if (currentReferrerAddr == address(0) || currentUserAddr == owner()) break;
            User storage referrer = userInfo[currentReferrerAddr];

            if (plan == PlanType.UNITY) {
                if (referrer.unityPlan.unlockedLevels >= i + 1) {
                    totalTrasfered += _transferReward(currentReferrerAddr, amount, i, plan);
                }
            } else if (plan == PlanType.UNIRX) {
                if (referrer.unirxPlan.unlockedLevels >= i + 1) {
                    totalTrasfered += _transferReward(currentReferrerAddr, amount, i, plan);
                }
            } else {
                if (referrer.stakePlan.unlockedLevels >= i + 1) {
                    totalTrasfered += _transferReward(currentReferrerAddr, amount, i, plan);
                }
            }

            currentUserAddr = currentReferrerAddr;
            currentReferrerAddr = referrer.referrer;
        }
        if (amount > totalTrasfered) {
            usdt.safeTransfer(feeWallet, amount - totalTrasfered);
        }
    }

    function _transferReward(address receiver, uint256 amount, uint256 level, PlanType plan)
        internal
        returns (uint256)
    {
        (uint256 toSend, uint256 toLiquify, uint256 toCredit) = _calculateRewardAmounts(amount, level, plan);

        User storage u = userInfo[receiver];

        // ───────────────────────────────────────────────────────────
        // if the receiver is ALREADY in this plan we behave exactly
        // as before; otherwise we keep the whole amount for him
        // ───────────────────────────────────────────────────────────
        bool active = (plan == PlanType.UNITY && u.unityPlan.isActive)
            || (plan == PlanType.UNIRX && u.unirxPlan.isActive) || (plan == PlanType.STAKE && u.stakePlan.isActive);

        if (active) {
            if (plan == PlanType.STAKE) {
                if (userStakes[receiver].length == 0) {
                    u.stakePlan.credit += toSend + toCredit;
                    u.stakePlan.totalReward += toSend;
                } else {
                    usdt.safeTransfer(receiver, toSend);
                    u.stakePlan.totalReward += toSend;
                    u.stakePlan.credit += toCredit;
                    yieldSoFar[u.userAddress] += toSend;
                }
            } else {
                usdt.safeTransfer(receiver, toSend);
            }
        } else {
            _pending[receiver][uint8(plan)] += toSend + toCredit;
            // try to switch the plan on if threshold reached
            _tryActivate(u, plan);
        }

        if (toLiquify > 0) {
            usdtLiquidity += toLiquify;
        }

        if (plan == PlanType.STAKE) {
            if (yieldSoFar[u.userAddress] > u.stakePlan.entryAmount * 3) {
                _closeAllPositions(u.userAddress);
                yieldSoFar[u.userAddress] = 0;
            }
        } else if (plan == PlanType.UNITY) {
            u.unityPlan.totalReward += toSend;
            u.unityPlan.credit += toCredit;
        } else {
            u.unirxPlan.totalReward += toSend;
            u.unirxPlan.credit += toCredit;
        }

        return toSend + toLiquify + toCredit;
    }

    function _tryActivate(User storage u, PlanType plan) private {
        if (plan == PlanType.UNITY && u.unityPlan.isActive) return;
        if (plan == PlanType.UNIRX && u.unirxPlan.isActive) return;
        if (plan == PlanType.STAKE && u.stakePlan.isActive) return;

        uint256 need = _level1Entrance(plan);
        uint256 kept = _pending[u.userAddress][uint8(plan)];

        if (kept < need) return; // still not enough
        usdt.safeTransfer(u.userAddress, need);

        if (plan == PlanType.UNITY) {
            u.unityPlan.isActive = true;
            u.unityPlan.entryAmount = need;
            u.unityPlan.credit = kept - need;
            u.unityPlan.totalReward += need;
            _mintUnityEquivalent(u.userAddress, need, price()); // lock UNITY for a year
        } else if (plan == PlanType.UNIRX) {
            u.unirxPlan.isActive = true;
            u.unirxPlan.entryAmount = need;
            u.unirxPlan.credit = kept - need;
            u.unirxPlan.totalReward += need;
            _mintUnirxTokens(u.userAddress, need);
        } else {
            u.stakePlan.isActive = true;
            u.stakePlan.entryAmount = need;
            u.stakePlan.credit = kept - need;
            u.stakePlan.totalReward += need;
            userStakes[u.userAddress].push(
                Stake({amount: need, startTimestamp: block.timestamp, lastClaim: block.timestamp, rewardClaimed: 0})
            );
            stakers.push(u.userAddress);
        }

        _pending[u.userAddress][uint8(plan)] = 0;
    }

    function _calculateRewardAmounts(uint256 amount, uint256 level, PlanType plan)
        internal
        view
        returns (uint256 send, uint256 liquidity, uint256 credit)
    {
        uint256 amountOwned = (amount * rewardPercentages[level]) / 100;

        if (plan == PlanType.UNITY) {
            send = (amountOwned * 80) / 100;
            liquidity = (amountOwned * 10) / 100;
            credit = (amountOwned * 10) / 100;
        } else if (plan == PlanType.UNIRX) {
            send = (amountOwned * 90) / 100;
            liquidity = 0;
            credit = (amountOwned * 10) / 100;
        } else {
            // STAKE
            send = (amountOwned * 90) / 100;
            liquidity = 0;
            credit = (amountOwned * 10) / 100;
        }
    }

    /// @notice Calculates the reward breakdown.
    function _calculateRewardStake(uint256 amount) internal view returns (uint256) {
        if (amount < LEVEL2_ENTRANCE_STAKE) {
            return (amount * stakeRewards[0]) / 100;
        } else if (amount < LEVEL3_ENTRANCE_STAKE) {
            return (amount * stakeRewards[1]) / 100;
        } else if (amount < LEVEL4_ENTRANCE_STAKE) {
            return (amount * stakeRewards[2]) / 100;
        } else if (amount < LEVEL5_ENTRANCE_STAKE) {
            return (amount * stakeRewards[3]) / 100;
        } else if (amount >= LEVEL5_ENTRANCE_STAKE) {
            return (amount * stakeRewards[4]) / 100;
        } else {
            return 0;
        }
    }

    /// @notice Mints Unity Unity equivalent to the provided usdt amount.
    function _mintUnityEquivalent(address userAddr, uint256 entryUSDT, uint256 priceBeforeAction) internal {
        uint256 unityEquivalent = (entryUSDT * PRICE_DECIMALS * 1e12) / priceBeforeAction;
        locks[userAddr].push(Lock({amount: unityEquivalent, releaseTime: block.timestamp + LOCK_DURATION}));
    }

    function _mintUnirxTokens(address userAddr, uint256 entryUSDT) internal {
        unirxToken.mint(userAddr, entryUSDT * 1e12);
    }

    /**
     * @notice Determines unlocked levels based on entry amount and number of directs for a specific plan.
     * @param _user The user's address.
     * @param plan The plan for which to calculate unlocked levels.
     * @return The number of unlocked referral levels.
     */
    function _getUnlockedLevels(address _user, PlanType plan) internal view returns (uint256) {
        User storage user = userInfo[_user];
        uint256 directs = user.directs;
        if (_user == owner()) return 20;

        if (plan == PlanType.STAKE) {
            uint256 amount = user.stakePlan.entryAmount;
            if (!user.stakePlan.isActive || directs == 0 || amount < LEVEL2_ENTRANCE_STAKE) {
                return levelThresholdsStake[0];
            }
            if (amount < LEVEL3_ENTRANCE_STAKE) return levelThresholdsStake[1];
            if (amount < LEVEL4_ENTRANCE_STAKE) {
                return (directs >= 2) ? levelThresholdsStake[2] : levelThresholdsStake[1];
            }
            if (amount < LEVEL5_ENTRANCE_STAKE) {
                return (directs >= 3)
                    ? levelThresholdsStake[3]
                    : (directs == 2 ? levelThresholdsStake[2] : levelThresholdsStake[1]);
            }
            if (amount >= LEVEL5_ENTRANCE_STAKE) {
                return (directs >= 4)
                    ? levelThresholdsStake[4]
                    : (
                        directs == 3
                            ? levelThresholdsStake[3]
                            : (directs == 2 ? levelThresholdsStake[2] : levelThresholdsStake[1])
                    );
            }
        } else if (plan == PlanType.UNITY) {
            // UNITY and UNIRX plans share the same level logic
            uint256 amount = user.unityPlan.entryAmount;
            if (!user.unityPlan.isActive || directs == 0 || amount < LEVEL2_ENTRANCE) {
                return levelThresholds[0];
            }
            if (amount < LEVEL3_ENTRANCE) return levelThresholds[1];
            if (amount < LEVEL4_ENTRANCE) {
                return (directs >= 2) ? levelThresholdsStake[2] : levelThresholdsStake[1];
            }
            if (amount >= LEVEL4_ENTRANCE) {
                return (directs >= 3) ? levelThresholds[3] : (directs == 2 ? levelThresholds[2] : levelThresholds[1]);
            }
        } else {
            // UNITY and UNIRX plans share the same level logic
            uint256 amount = user.unirxPlan.entryAmount;
            if (!user.unirxPlan.isActive || directs == 0 || amount < LEVEL2_ENTRANCE) {
                return levelThresholds[0];
            }
            if (amount < LEVEL3_ENTRANCE) return levelThresholds[1];
            if (amount < LEVEL4_ENTRANCE) return (directs >= 2) ? levelThresholds[2] : levelThresholds[1];
            if (amount >= LEVEL4_ENTRANCE) {
                return (directs >= 3) ? levelThresholds[3] : (directs == 2 ? levelThresholds[2] : levelThresholds[1]);
            }
        }
        return 2;
    }

    // =============================================================
    //                     UPGRADE & PAYMENT HELPERS
    // =============================================================

    function _processUpgradePayment(User storage user, uint256 upgradeAmount, uint256 priceBeforeAction, PlanType plan)
        internal
    {
        uint256 amountWithFee = upgradeAmount;
        uint256 fee = 0;
        if (plan == PlanType.UNITY) {
            fee = (upgradeAmount * REGISTRATION_FEE) / DIVIDE;
            amountWithFee += fee;
            usdtLiquidity += fee;
        }

        if (amountWithFee > user.firstDirectLockAmount) {
            uint256 diff = amountWithFee - user.firstDirectLockAmount;
            uint256 credit = plan == PlanType.UNITY ? user.unityPlan.credit : user.unirxPlan.credit;
            if (diff > credit) {
                uint256 amountToTransfer = diff - credit;
                if (plan == PlanType.UNITY) {
                    user.unityPlan.credit = 0;
                } else {
                    user.unirxPlan.credit = 0;
                }

                if (amountToTransfer > fee) {
                    if (plan == PlanType.UNITY) {
                        _mintUnityEquivalent(user.userAddress, amountToTransfer - fee, priceBeforeAction);
                    } else {
                        _mintUnirxTokens(user.userAddress, amountToTransfer - fee);
                    }
                }
                usdt.safeTransferFrom(user.userAddress, address(this), amountToTransfer);
            } else {
                if (plan == PlanType.UNITY) {
                    user.unityPlan.credit -= diff;
                } else {
                    user.unirxPlan.credit -= diff;
                }
            }
            user.firstDirectLockAmount = 0;
        } else {
            user.firstDirectLockAmount -= amountWithFee;
        }
    }

    function _processReferrerReward(User storage user, uint256 upgradeAmount, PlanType plan) internal {
        if (userInfo[user.referrer].firstDirect == user.userAddress) {
            _handleFirstReferralUpgrade(user, user.referrer, upgradeAmount, plan);
        } else {
            _distributeRewards(user.userAddress, user.referrer, upgradeAmount, plan);
        }
    }

    /// @dev Deactivates UNITY, UNIRX and STAKE plans and removes all stakes.
    function _closeAllPositions(address user) internal {
        User storage u = userInfo[user];

        u.stakePlan.entryAmount = 0;
        u.stakePlan.unlockedLevels = 2;

        // 2.  Delete every running stake the user still has
        delete userStakes[user];
    }

    // =============================================================
    //                         PUBLIC GETTERS
    // =============================================================

    function getUser(address userAddr) external view returns (User memory) {
        return userInfo[userAddr];
    }

    function getUserByUsername(string memory username) external view returns (User memory) {
        return userInfo[usernameToAddressMapping[username]];
    }

    function getUsers() external view returns (address[] memory) {
        return userAddresses;
    }

    function getLocks(address userAddr) external view returns (Lock[] memory) {
        return locks[userAddr];
    }

    /// @notice Returns overall contract stage details.
    function getContractStage() external view returns (uint256[] memory) {
        uint256 unitySupply = totalSupply();
        uint256 currentPrice = price();
        uint256[] memory stage = new uint256[](4);
        stage[0] = totalUsers;
        stage[1] = usdtLiquidity;
        stage[2] = unitySupply;
        stage[3] = currentPrice;
        return stage;
    }

    /// @notice How much is currently withdrawable across all your stakes
    function availableRewards(address user) public view returns (uint256) {
        uint256 total;
        Stake[] storage stakes = userStakes[user];

        for (uint256 i = 0; i < stakes.length; ++i) {
            Stake memory s = stakes[i];
            uint256 elapsed = block.timestamp - s.lastClaim;
            uint256 periods = elapsed / MONTH_SECONDS;
            uint256 interest = _calculateRewardStake(s.amount) * periods;
            if (interest + s.rewardClaimed > s.amount * 2) {
                total += s.amount * 2 - s.rewardClaimed;
            } else {
                total += interest;
            }
        }
        return total;
    }

    /// @notice Total withdrawable rewards across *all* stakers
    function totalAvailableRewards() public view returns (uint256) {
        uint256 grandTotal;

        // assuming you have: address[] public stakers;
        for (uint256 j = 0; j < stakers.length; ++j) {
            address user = stakers[j];
            grandTotal += availableRewards(user);
        }

        return grandTotal;
    }

    function getUserStakes(address user) public view returns (Stake[] memory) {
        return userStakes[user];
    }

    function _level1Entrance(PlanType plan) private view returns (uint256) {
        if (plan == PlanType.STAKE) return LEVEL1_ENTRANCE_STAKE;
        return LEVEL1_ENTRANCE; // UNITY or UNIRX
    }

    /// @notice Sum down‐line entryAmounts separately for each plan (BFS, iterative)
    function sumDownlineByPlan(address _user)
        external
        view
        returns (
            uint256 unityValume,
            uint256 unirxValume,
            uint256 stakeValume,
            uint256 unityMembers,
            uint256 unirxMembers,
            uint256 stakeMembers,
            uint256 members
        )
    {
        // 1) Initialize a dynamic queue in memory with the first‑level directs
        address[] memory initial = userInfo[_user].directsAddresses;
        // We'll grow `queue` as we go
        address[] memory queue = initial;
        uint256 head = 0;

        // 2) Process until we've visited every queued address
        while (head < queue.length) {
            address current = queue[head++];
            User storage u = userInfo[current];

            // 3) Accumulate this node’s three plan entryAmounts
            unityValume += u.unityPlan.entryAmount;
            unirxValume += u.unirxPlan.entryAmount;
            stakeValume += u.stakePlan.entryAmount;
            members++;
            if (u.unityPlan.isActive) {
                unityMembers++;
            }
            if (u.unirxPlan.isActive) {
                unirxMembers++;
            }
            if (u.stakePlan.isActive) {
                stakeMembers++;
            }

            // 4) Grab its children and append them to `queue`
            address[] storage kids = u.directsAddresses;
            uint256 oldLen = queue.length;
            uint256 newLen = oldLen + kids.length;
            address[] memory expanded = new address[](newLen);

            // copy over the existing queue
            for (uint256 i = 0; i < oldLen; i++) {
                expanded[i] = queue[i];
            }
            // append the new kids
            for (uint256 j = 0; j < kids.length; j++) {
                expanded[oldLen + j] = kids[j];
            }

            queue = expanded;
        }

        // return the three independent sums
    }

    // =============================================================
    //                    INTERNAL VALIDATION UTILS
    // =============================================================
    function _ensureSwapOpen() internal view {
        if (!swapOpenForAll) {
            // A user must be active in the UNITY plan to swap
            require(userInfo[msg.sender].unityPlan.isActive, "Only users in the UNITY plan can swap");
        }
    }

    function _validateAddress(address receiver) internal pure {
        require(receiver != address(0), "Invalid Receiver");
    }
}
