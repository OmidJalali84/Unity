// SPDX-License-Identifier: MIT
pragma solidity 0.8.22;

import {ERC20, IERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {PointToken} from "./PointToken.sol";
import {Pausable} from "@openzeppelin/contracts/utils/Pausable.sol";
import {console} from "forge-std/console.sol";

contract Pyramid is ERC20, Ownable, Pausable {
    using SafeERC20 for IERC20;

    // =============================================================
    //                            EVENTS
    // =============================================================

    event SwapOpened(uint256 time);
    event Swap(bool isFRVToDAI, address caller, address receiver, uint256 inputAmount, uint256 outputAmount);
    event Register(address indexed user, address indexed referrer, uint256 amount, string username, PlanType plan);
    event UpgradePlan(address indexed user, uint256 amount, PlanType plan);
    event AddLiquidity(address provider, uint256 amount);
    event WithdrawTokens(address indexed user, uint256 amount);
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
        TOKEN,
        POINT,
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
        PlanInfo tokenPlan;
        PlanInfo pointPlan;
        PlanInfo stakePlan;
    }

    struct Stake {
        uint256 amount; // DAI staked
        uint256 startTimestamp; // when stake began
        uint256 lastClaim; // when stake began
        uint256 rewardClaimed; // cumulative rewards already withdrawn
    }

    // =============================================================
    //                         STATE VARIABLES
    // =============================================================

    IERC20 public immutable dai;
    PointToken public immutable pointToken;

    uint256 public constant LOCK_DURATION = 2 minutes;
    uint256 public constant TRANSFER_FEE = 1;
    uint256 public constant BUY_FEE = 5;
    uint256 public constant SELL_FEE = 2;
    uint256 public constant REGISTRATION_FEE = 5; // Registration fee percentage
    uint256 public constant DIVIDE = 100;
    bool public swapOpenForAll;

    uint256 public constant PRICE_DECIMALS = 1e18;
    uint256 public daiLiquidity;

    uint256 private LEVEL1_ENTRANCE = 10e18;
    uint256 private constant LEVEL2_ENTRANCE = 50e18;
    uint256 private constant LEVEL3_ENTRANCE = 100e18;
    uint256 private constant LEVEL4_ENTRANCE = 300e18;
    uint256 private constant LEVEL5_ENTRANCE = 500e18;

    uint256 private LEVEL1_ENTRANCE_STAKE = 50e18;
    uint256 private constant LEVEL2_ENTRANCE_STAKE = 500e18;
    uint256 private constant LEVEL3_ENTRANCE_STAKE = 1000e18;
    uint256 private constant LEVEL4_ENTRANCE_STAKE = 5000e18;
    uint256 private constant LEVEL5_ENTRANCE_STAKE = 10000e18;

    uint256 public constant MONTH_SECONDS = 29 days;
    uint256 public constant MAX_REWARD_BP = 20000;
    uint256 public rewardRateBP = 1000;

    uint256[5] private levelThresholds = [2, 5, 10, 15, 20];
    uint256[20] private rewardPercentages = [10, 10, 10, 5, 5, 5, 5, 5, 3, 2, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1];

    uint256[5] private stakeRewards = [3, 5, 6, 7, 10];
    address[] private stakers;

    address[] internal userAddresses;
    uint256 public immutable startingDate;
    uint256 public totalUsers;

    address public supportiveWallet;
    bool public claimOpen;

    mapping(address => Lock[]) public locks;
    mapping(address => User) public userInfo;
    mapping(string => address) public usernameToAddressMapping;
    mapping(address => Stake[]) internal userStakes;
    mapping(address => uint256) public stakerEarnings;
    mapping(address => mapping(uint8 => uint256)) public _pending;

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
        if (plan == PlanType.TOKEN) {
            require(!userInfo[_user].tokenPlan.isActive, "User already in TOKEN plan");
        } else if (plan == PlanType.POINT) {
            require(!userInfo[_user].pointPlan.isActive, "User already in POINT plan");
        } else {
            require(!userInfo[_user].stakePlan.isActive, "User already in STAKE plan");
        }
        _;
    }

    // =============================================================
    //                         CONSTRUCTOR
    // =============================================================

    constructor(address _initialOwner, address _daiAddress, address _supportiveWallet)
        ERC20("Unity", "UNITY")
        Ownable(_initialOwner)
    {
        dai = IERC20(_daiAddress);
        pointToken = new PointToken();
        supportiveWallet = _supportiveWallet;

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
            tokenPlan: PlanInfo({
                isActive: true,
                entryAmount: LEVEL5_ENTRANCE,
                unlockedLevels: 20,
                totalReward: 0,
                credit: 0
            }),
            pointPlan: PlanInfo({isActive: false, entryAmount: 0, unlockedLevels: 2, totalReward: 0, credit: 0}),
            stakePlan: PlanInfo({isActive: false, entryAmount: 0, unlockedLevels: 2, totalReward: 0, credit: 0})
        });
        usernameToAddressMapping["Unity"] = _initialOwner;
        startingDate = block.timestamp;
        totalUsers++;
        userAddresses.push(_initialOwner);
    }

    // =============================================================
    //                      SWAP FUNCTIONALITY
    // =============================================================

    /// @notice Adds liquidity to the contract by transferring dai.
    function addLiquidity(uint256 amount) external {
        dai.safeTransferFrom(msg.sender, address(this), amount);
        daiLiquidity += amount;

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

    /// @notice Main swap function: swaps between FRV tokens and dai.
    /// @param receiver The address receiving the swapped tokens.
    /// @param isFRVtoDAI If true, swaps FRV for dai; otherwise swaps dai for FRV.
    /// @param inputAmount The amount of tokens to swap.
    function swap(address receiver, bool isFRVtoDAI, uint256 inputAmount) external validateSwap(receiver) {
        if (isFRVtoDAI) {
            _swapFRVForDAI(receiver, inputAmount);
        } else {
            _swapDAIForFRV(receiver, inputAmount);
        }
    }

    /// @notice Internal function to swap FRV tokens for dai.
    function _swapFRVForDAI(address receiver, uint256 frvAmount) internal {
        uint256 daiAmount = (frvAmount * price()) / PRICE_DECIMALS;
        uint256 fee = _calculateSwapFee(daiAmount, false);
        require(daiAmount > fee, "Invalid output. Increase input amount");
        _burn(msg.sender, frvAmount);
        uint256 amountToTransfer = daiAmount - fee;
        dai.safeTransfer(receiver, amountToTransfer);
        daiLiquidity -= amountToTransfer;

        emit Swap(true, msg.sender, receiver, frvAmount, daiAmount);
    }

    /// @notice Internal function to swap dai for FRV tokens.
    function _swapDAIForFRV(address receiver, uint256 daiAmount) internal {
        uint256 frvAmount = (daiAmount * PRICE_DECIMALS) / price();
        uint256 fee = _calculateSwapFee(daiAmount, true);
        require(frvAmount > 0, "Invalid output. Increase input amount");
        _mint(receiver, frvAmount);
        uint256 amountToTransfer = daiAmount + fee;
        dai.safeTransferFrom(msg.sender, address(this), amountToTransfer);
        daiLiquidity += amountToTransfer;
        emit Swap(false, msg.sender, receiver, daiAmount, frvAmount);
    }

    /// @notice Calculates the fee for a swap.
    function _calculateSwapFee(uint256 amount, bool isBuy) internal pure returns (uint256) {
        return isBuy ? (amount * BUY_FEE) / DIVIDE : (amount * SELL_FEE) / DIVIDE;
    }

    /// @notice Calculates the current token price.
    function price() public view returns (uint256) {
        if (totalSupply() == 0) {
            return PRICE_DECIMALS / 10000;
        }
        return (daiLiquidity * PRICE_DECIMALS) / totalSupply();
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

    /// @notice Returns the total amount of tokens that are unlocked (i.e. expired) for an account.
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
     * @param registrationAmount The amount of DAI for registration.
     * @param username The desired username (only used if the user is new).
     * @param plan The plan to register for (TOKEN, POINT, or STAKE).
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
        if (plan == PlanType.TOKEN) {
            uint256 priceBeforeAction = price();
            uint256 fee = (registrationAmount * REGISTRATION_FEE) / 100;
            uint256 amountToTransfer = registrationAmount + fee;
            daiLiquidity += fee;
            dai.safeTransferFrom(msg.sender, address(this), amountToTransfer);

            if (userInfo[_referrer].firstDirect == address(0) || userInfo[_referrer].firstDirect == _user) {
                userInfo[_referrer].firstDirect = _user;
                _handleFirstReferralAction(_referrer, registrationAmount, plan);
            } else {
                _distributeRewards(_user, _referrer, registrationAmount, plan);
            }
            _mintTokenEquivalent(_user, registrationAmount, priceBeforeAction);
            user.tokenPlan.isActive = true;
            user.tokenPlan.entryAmount = registrationAmount;
        } else if (plan == PlanType.POINT) {
            dai.safeTransferFrom(msg.sender, address(this), registrationAmount);
            if (userInfo[_referrer].firstDirect == address(0) || userInfo[_referrer].firstDirect == _user) {
                userInfo[_referrer].firstDirect = _user;
                _handleFirstReferralAction(_referrer, registrationAmount, plan);
            } else {
                _distributeRewards(_user, _referrer, registrationAmount, plan);
            }
            _mintPointTokens(_user, registrationAmount);
            user.pointPlan.isActive = true;
            user.pointPlan.entryAmount = registrationAmount;
        } else {
            // PlanType.STAKE
            uint256 amountToDistribute = (registrationAmount * 25) / 100;
            dai.safeTransferFrom(msg.sender, supportiveWallet, registrationAmount - amountToDistribute);
            dai.safeTransferFrom(msg.sender, address(this), amountToDistribute);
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
            dai.safeTransfer(_user, pending);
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

        userInfo[_user].tokenPlan.unlockedLevels = _getUnlockedLevels(_user, PlanType.TOKEN);
        userInfo[_user].pointPlan.unlockedLevels = _getUnlockedLevels(_user, PlanType.POINT);
        userInfo[_user].stakePlan.unlockedLevels = _getUnlockedLevels(_user, PlanType.STAKE);

        if (plan == PlanType.TOKEN) {
            userInfo[_referrer].tokenPlan.unlockedLevels = _getUnlockedLevels(_referrer, PlanType.TOKEN);
        } else if (plan == PlanType.POINT) {
            userInfo[_referrer].pointPlan.unlockedLevels = _getUnlockedLevels(_referrer, PlanType.POINT);
        } else {
            userInfo[_referrer].stakePlan.unlockedLevels = _getUnlockedLevels(_referrer, PlanType.STAKE);
        }

        emit Register(_user, _referrer, registrationAmount, username, plan);
    }

    /**
     * @notice Upgrades a user's investment in a specific plan.
     * @param upgradeAmount The additional amount of DAI to invest.
     * @param planToUpgrade The plan to which the upgrade applies.
     */
    function upgradePlan(uint256 upgradeAmount, PlanType planToUpgrade) external {
        User storage user = userInfo[msg.sender];
        require(user.userAddress != address(0), "Not a user");
        require(upgradeAmount >= 10e18, "Upgrade amount must be at least $10");

        if (planToUpgrade == PlanType.TOKEN) {
            require(user.tokenPlan.isActive, "Not in TOKEN plan");
            uint256 priceBeforeAction = price();
            user.tokenPlan.entryAmount += upgradeAmount;
            _processUpgradePayment(user, upgradeAmount, priceBeforeAction, planToUpgrade);
        } else if (planToUpgrade == PlanType.POINT) {
            require(user.pointPlan.isActive, "Not in POINT plan");
            user.pointPlan.entryAmount += upgradeAmount;
            _processUpgradePayment(user, upgradeAmount, 0, planToUpgrade); // price not needed
        } else {
            revert("Use stakeMore() for STAKE plan upgrades");
        }

        if (planToUpgrade == PlanType.TOKEN) {
            userInfo[msg.sender].tokenPlan.unlockedLevels = _getUnlockedLevels(msg.sender, PlanType.TOKEN);
        } else {
            userInfo[msg.sender].pointPlan.unlockedLevels = _getUnlockedLevels(msg.sender, PlanType.POINT);
        }
        _processReferrerReward(user, upgradeAmount, planToUpgrade);

        emit UpgradePlan(msg.sender, upgradeAmount, planToUpgrade);
    }

    /// @notice Allows users to withdraw unlocked tokens.
    /// Unlocked tokens are those whose lock period has expired.
    function withdrawTokens() external {
        // The unlocked amount is the difference.
        uint256 amountToMint = unlockedAmount(msg.sender);
        require(amountToMint > 0, "No unlocked tokens available");
        _updateLocks(msg.sender);
        // Mint the unlocked tokens to the caller.
        _mint(msg.sender, amountToMint);

        emit WithdrawTokens(msg.sender, amountToMint);
    }

    // =============================================================
    //                           Stake
    // =============================================================

    function stakeMore(uint256 daiAmount) external whenNotPaused {
        require(daiAmount >= LEVEL1_ENTRANCE_STAKE, "Cannot stake less than level 1 entrance");
        User storage user = userInfo[msg.sender];
        require(user.stakePlan.isActive, "Not registered in STAKE plan");

        uint256 stakeCredit = user.stakePlan.credit;
        if (stakeCredit < daiAmount) {
            dai.safeTransferFrom(msg.sender, address(this), daiAmount - stakeCredit);
            user.stakePlan.credit = 0;
        } else {
            user.stakePlan.credit -= daiAmount;
        }
        uint256 amountToDistribute = (daiAmount * 25) / 100;
        dai.safeTransfer(supportiveWallet, daiAmount - amountToDistribute);

        user.stakePlan.entryAmount += daiAmount;
        user.stakePlan.unlockedLevels = _getUnlockedLevels(msg.sender, PlanType.STAKE);

        _distributeRewards(msg.sender, user.referrer, amountToDistribute, PlanType.STAKE);

        userStakes[msg.sender].push(
            Stake({amount: daiAmount, startTimestamp: block.timestamp, lastClaim: block.timestamp, rewardClaimed: 0})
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
        dai.safeTransferFrom(supportiveWallet, msg.sender, toPay);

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

        if (plan == PlanType.TOKEN) {
            uint256 referrerEntryAmount = userInfo[referrerAddr].tokenPlan.entryAmount;

            if (!referrer.tokenPlan.isActive) {
                uint256 ownerShare = amount * 10 / 100;
                dai.safeTransfer(owner(), ownerShare);
                _pending[referrerAddr][uint8(plan)] += (amount - ownerShare);
                _tryActivate(referrer, plan);
            } else if (referrerEntryAmount >= amount) {
                uint256 ownerShare = amount * 10 / 100;
                dai.safeTransfer(owner(), ownerShare);
                dai.safeTransfer(referrerAddr, amount - ownerShare);
                userInfo[referrerAddr].tokenPlan.totalReward += (amount - ownerShare);
            } else {
                uint256 ownerShare1 = referrerEntryAmount * 10 / 100;
                dai.safeTransfer(referrerAddr, referrerEntryAmount - ownerShare1);
                userInfo[referrerAddr].tokenPlan.totalReward += (referrerEntryAmount - ownerShare1);
                uint256 diff = (amount - referrerEntryAmount);
                uint256 ownerShare2 = diff * 10 / 100;
                dai.safeTransfer(owner(), ownerShare1 + ownerShare2);
                userInfo[referrerAddr].firstDirectLockAmount += (diff - ownerShare2);
            }
        } else {
            uint256 referrerEntryAmount = userInfo[referrerAddr].pointPlan.entryAmount;
            if (!referrer.pointPlan.isActive) {
                uint256 ownerShare = amount * 30 / 100;
                dai.safeTransfer(owner(), ownerShare);
                _pending[referrerAddr][uint8(plan)] += (amount - ownerShare);
                _tryActivate(referrer, plan);
            } else if (referrerEntryAmount >= amount) {
                uint256 ownerShare = amount * 30 / 100;
                dai.safeTransfer(owner(), ownerShare);
                dai.safeTransfer(referrerAddr, amount - ownerShare);
                userInfo[referrerAddr].pointPlan.totalReward += (amount - ownerShare);
            } else {
                uint256 ownerShare1 = referrerEntryAmount * 30 / 100;
                dai.safeTransfer(referrerAddr, referrerEntryAmount - ownerShare1);
                userInfo[referrerAddr].pointPlan.totalReward += (referrerEntryAmount - ownerShare1);
                uint256 diff = (amount - referrerEntryAmount);
                uint256 ownerShare2 = diff * 30 / 100;
                dai.safeTransfer(owner(), ownerShare1 + ownerShare2);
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
        if (plan == PlanType.TOKEN) {
            User storage referrer = userInfo[referrerAddr];
            uint256 userEntryAmount = user.tokenPlan.entryAmount;
            uint256 referrerEntryAmount = referrer.tokenPlan.entryAmount;

            if (!referrer.tokenPlan.isActive) {
                uint256 ownerShare = amountToUpgrade * 10 / 100;
                dai.safeTransfer(owner(), ownerShare);
                _pending[referrerAddr][uint8(plan)] += amountToUpgrade - ownerShare;
                _tryActivate(referrer, plan);
            } else if (referrerEntryAmount >= userEntryAmount) {
                uint256 ownerShare = amountToUpgrade * 10 / 100;
                dai.safeTransfer(referrer.userAddress, amountToUpgrade - ownerShare);
                dai.safeTransfer(owner(), ownerShare);
                referrer.tokenPlan.unlockedLevels += (amountToUpgrade - ownerShare);
            } else {
                if (userEntryAmount - amountToUpgrade >= referrerEntryAmount) {
                    uint256 ownerShare = amountToUpgrade * 10 / 100;
                    dai.safeTransfer(owner(), ownerShare);
                    referrer.firstDirectLockAmount += (amountToUpgrade - ownerShare);
                } else {
                    uint256 diff = userEntryAmount - referrerEntryAmount;
                    uint256 amountToSend = amountToUpgrade - diff;
                    uint256 ownerShare1 = amountToSend * 10 / 100;
                    uint256 ownerShare2 = diff * 10 / 100;
                    dai.safeTransfer(referrer.userAddress, amountToSend - ownerShare1);
                    dai.safeTransfer(owner(), ownerShare1 + ownerShare2);
                    referrer.tokenPlan.unlockedLevels += amountToSend - ownerShare1;
                    referrer.firstDirectLockAmount += (diff - ownerShare2);
                }
            }
        } else {
            User storage referrer = userInfo[referrerAddr];
            uint256 userEntryAmount = user.pointPlan.entryAmount;
            uint256 referrerEntryAmount = referrer.pointPlan.entryAmount;

            if (!referrer.pointPlan.isActive) {
                uint256 ownerShare = amountToUpgrade * 30 / 100;
                dai.safeTransfer(owner(), ownerShare);
                _pending[referrerAddr][uint8(plan)] += amountToUpgrade - ownerShare;
                _tryActivate(referrer, plan);
            } else if (referrerEntryAmount >= userEntryAmount) {
                uint256 ownerShare = amountToUpgrade * 30 / 100;
                dai.safeTransfer(referrer.userAddress, amountToUpgrade - ownerShare);
                dai.safeTransfer(owner(), ownerShare);
                referrer.pointPlan.unlockedLevels += (amountToUpgrade - ownerShare);
            } else {
                if (userEntryAmount - amountToUpgrade >= referrerEntryAmount) {
                    uint256 ownerShare = amountToUpgrade * 30 / 100;
                    dai.safeTransfer(owner(), ownerShare);
                    referrer.firstDirectLockAmount += (amountToUpgrade - ownerShare);
                } else {
                    uint256 diff = userEntryAmount - referrerEntryAmount;
                    uint256 amountToSend = amountToUpgrade - diff;
                    uint256 ownerShare1 = amountToSend * 30 / 100;
                    uint256 ownerShare2 = diff * 30 / 100;
                    dai.safeTransfer(referrer.userAddress, amountToSend - ownerShare1);
                    dai.safeTransfer(owner(), ownerShare1 + ownerShare2);
                    referrer.pointPlan.unlockedLevels += amountToSend - ownerShare1;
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

            if (plan == PlanType.TOKEN) {
                if (referrer.tokenPlan.unlockedLevels >= i + 1) {
                    totalTrasfered += _transferReward(currentReferrerAddr, amount, i, plan);
                }
            } else if (plan == PlanType.POINT) {
                if (referrer.pointPlan.unlockedLevels >= i + 1) {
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
            dai.transfer(owner(), amount - totalTrasfered);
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
        bool active = (plan == PlanType.TOKEN && u.tokenPlan.isActive)
            || (plan == PlanType.POINT && u.pointPlan.isActive) || (plan == PlanType.STAKE && u.stakePlan.isActive);

        if (active) {
            dai.safeTransfer(receiver, toSend);
        } else {
            _pending[receiver][uint8(plan)] += toSend;
            // try to switch the plan on if threshold reached
            _tryActivate(u, plan);
        }

        if (toLiquify > 0) {
            daiLiquidity += toLiquify;
        }

        if (plan == PlanType.STAKE) {
            u.stakePlan.totalReward += toSend;
            u.stakePlan.credit += toCredit;
        } else if (plan == PlanType.TOKEN) {
            u.tokenPlan.totalReward += toSend;
            u.tokenPlan.credit += toCredit;
        } else {
            u.pointPlan.totalReward += toSend;
            u.pointPlan.credit += toCredit;
        }

        return toSend + toLiquify + toCredit;
    }

    function _tryActivate(User storage u, PlanType plan) private {
        if (plan == PlanType.TOKEN && u.tokenPlan.isActive) return;
        if (plan == PlanType.POINT && u.pointPlan.isActive) return;
        if (plan == PlanType.STAKE && u.stakePlan.isActive) return;

        uint256 need = _level1Entrance(plan);
        uint256 kept = _pending[u.userAddress][uint8(plan)];

        if (kept < need) return; // still not enough
        dai.safeTransfer(u.userAddress, need);

        if (plan == PlanType.TOKEN) {
            u.tokenPlan.isActive = true;
            u.tokenPlan.entryAmount = need;
            u.tokenPlan.credit = kept - need;
            u.tokenPlan.totalReward += need;
            _mintTokenEquivalent(u.userAddress, need, price()); // lock UNITY for a year
        } else if (plan == PlanType.POINT) {
            u.pointPlan.isActive = true;
            u.pointPlan.entryAmount = need;
            u.pointPlan.credit = kept - need;
            u.pointPlan.totalReward += need;
            _mintPointTokens(u.userAddress, need);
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

        if (plan == PlanType.TOKEN) {
            send = (amountOwned * 80) / 100;
            liquidity = (amountOwned * 10) / 100;
            credit = (amountOwned * 10) / 100;
        } else if (plan == PlanType.POINT) {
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

    /// @notice Mints FRV tokens equivalent to the provided dai amount.
    function _mintTokenEquivalent(address userAddr, uint256 entryDAI, uint256 priceBeforeAction) internal {
        uint256 frvEquivalent = (entryDAI * PRICE_DECIMALS) / priceBeforeAction;
        locks[userAddr].push(Lock({amount: frvEquivalent, releaseTime: block.timestamp + LOCK_DURATION}));
    }

    function _mintPointTokens(address userAddr, uint256 entryDAI) internal {
        pointToken.mint(userAddr, entryDAI);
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
            if (!user.stakePlan.isActive || directs == 0 || amount < LEVEL2_ENTRANCE_STAKE) return levelThresholds[0];
            if (amount < LEVEL3_ENTRANCE_STAKE) return levelThresholds[1];
            if (amount < LEVEL4_ENTRANCE_STAKE) return (directs >= 2) ? levelThresholds[2] : levelThresholds[1];
            if (amount < LEVEL5_ENTRANCE_STAKE) {
                return (directs >= 3) ? levelThresholds[3] : (directs == 2 ? levelThresholds[2] : levelThresholds[1]);
            }
            if (amount >= LEVEL5_ENTRANCE_STAKE) {
                return (directs >= 4)
                    ? levelThresholds[4]
                    : (directs == 3 ? levelThresholds[3] : (directs == 2 ? levelThresholds[2] : levelThresholds[1]));
            }
        } else if (plan == PlanType.TOKEN) {
            // TOKEN and POINT plans share the same level logic
            uint256 amount = user.tokenPlan.entryAmount;
            if (!user.tokenPlan.isActive || directs == 0 || amount < LEVEL2_ENTRANCE) {
                return levelThresholds[0];
            }
            if (amount < LEVEL3_ENTRANCE) return levelThresholds[1];
            if (amount < LEVEL4_ENTRANCE) return (directs >= 2) ? levelThresholds[2] : levelThresholds[1];
            if (amount < LEVEL5_ENTRANCE) {
                return (directs >= 3) ? levelThresholds[3] : (directs == 2 ? levelThresholds[2] : levelThresholds[1]);
            }
            if (amount >= LEVEL5_ENTRANCE) {
                return (directs >= 4)
                    ? levelThresholds[4]
                    : (directs == 3 ? levelThresholds[3] : (directs == 2 ? levelThresholds[2] : levelThresholds[1]));
            }
        } else {
            // TOKEN and POINT plans share the same level logic
            uint256 amount = user.pointPlan.entryAmount;
            if (!user.pointPlan.isActive || directs == 0 || amount < LEVEL2_ENTRANCE) {
                return levelThresholds[0];
            }
            if (amount < LEVEL3_ENTRANCE) return levelThresholds[1];
            if (amount < LEVEL4_ENTRANCE) return (directs >= 2) ? levelThresholds[2] : levelThresholds[1];
            if (amount < LEVEL5_ENTRANCE) {
                return (directs >= 3) ? levelThresholds[3] : (directs == 2 ? levelThresholds[2] : levelThresholds[1]);
            }
            if (amount >= LEVEL5_ENTRANCE) {
                return (directs >= 4)
                    ? levelThresholds[4]
                    : (directs == 3 ? levelThresholds[3] : (directs == 2 ? levelThresholds[2] : levelThresholds[1]));
            }
        }
        return 0;
    }

    // =============================================================
    //                     UPGRADE & PAYMENT HELPERS
    // =============================================================

    function _processUpgradePayment(User storage user, uint256 upgradeAmount, uint256 priceBeforeAction, PlanType plan)
        internal
    {
        uint256 amountWithFee = upgradeAmount;
        uint256 fee = 0;
        if (plan == PlanType.TOKEN) {
            fee = (upgradeAmount * REGISTRATION_FEE) / DIVIDE;
            amountWithFee += fee;
            daiLiquidity += fee;
        }

        if (amountWithFee > user.firstDirectLockAmount) {
            uint256 diff = amountWithFee - user.firstDirectLockAmount;
            uint256 credit = plan == PlanType.TOKEN ? user.tokenPlan.credit : user.pointPlan.credit;
            if (diff > credit) {
                uint256 amountToTransfer = diff - credit;
                if (plan == PlanType.TOKEN) {
                    user.tokenPlan.credit = 0;
                } else {
                    user.pointPlan.credit = 0;
                }

                if (amountToTransfer > fee) {
                    if (plan == PlanType.TOKEN) {
                        _mintTokenEquivalent(user.userAddress, amountToTransfer - fee, priceBeforeAction);
                    } else {
                        _mintPointTokens(user.userAddress, amountToTransfer - fee);
                    }
                }
                dai.safeTransferFrom(user.userAddress, address(this), amountToTransfer);
            } else {
                if (plan == PlanType.TOKEN) {
                    user.tokenPlan.credit -= diff;
                } else {
                    user.pointPlan.credit -= diff;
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
        uint256 tokenSupply = totalSupply();
        uint256 currentPrice = price();
        uint256[] memory stage = new uint256[](4);
        stage[0] = totalUsers;
        stage[1] = daiLiquidity;
        stage[2] = tokenSupply;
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
        return LEVEL1_ENTRANCE; // TOKEN or POINT
    }

    /// @notice Sum down‐line entryAmounts separately for each plan (BFS, iterative)
    function sumDownlineByPlan(address _user)
        external
        view
        returns (
            uint256 tokenValume,
            uint256 pointValume,
            uint256 stakeValume,
            uint256 tokenMembers,
            uint256 pointMembers,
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
            tokenValume += u.tokenPlan.entryAmount;
            pointValume += u.pointPlan.entryAmount;
            stakeValume += u.stakePlan.entryAmount;
            members++;
            if (u.tokenPlan.isActive) {
                tokenMembers++;
            }
            if (u.pointPlan.isActive) {
                pointMembers++;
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
            // A user must be active in the TOKEN plan to swap
            require(userInfo[msg.sender].tokenPlan.isActive, "Only users in the TOKEN plan can swap");
        }
    }

    function _validateAddress(address receiver) internal pure {
        require(receiver != address(0), "Invalid Receiver");
    }
}
