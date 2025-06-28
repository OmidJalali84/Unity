// SPDX-License-Identifier: MIT
pragma solidity 0.8.22;

import {ERC20, IERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {PointToken} from "./PointToken.sol";
import {Pausable} from "@openzeppelin/contracts/utils/Pausable.sol";

contract Pyramid is ERC20, Ownable, Pausable {
    using SafeERC20 for IERC20;

    //@

    // =============================================================
    //                            ENUMS & STRUCTS
    // =============================================================

    event SwapOpened(uint256 time);
    event Swap(bool isFRVToDAI, address caller, address receiver, uint256 inputAmount, uint256 outputAmount);
    event Register(address indexed user, address indexed referrer, uint256 amount, string username);
    event UpgradePlan(address indexed user, uint256 amount);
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

    /// @notice Structure to store user details.
    struct User {
        address userAddress;
        string username;
        address referrer;
        string referrerUsername;
        address firstDirect;
        uint256 registrationTime;
        uint256 unlockedLevels;
        uint256 registerAmount;
        uint256 entryAmount;
        uint256 firstDirectLockAmount;
        uint256 directs;
        uint256 totalReward;
        uint256 credit;
        Plan plan;
    }

    struct Stake {
        uint256 amount; // DAI staked
        uint256 startTimestamp; // when stake began
        uint256 lastClaim; // when stake began
        uint256 rewardClaimed; // cumulative rewards already withdrawn
    }

    enum Plan {
        NOT_USER,
        TOKEN,
        POINT,
        STAKE
    }

    // =============================================================
    //                         STATE VARIABLES
    // =============================================================

    IERC20 public immutable dai;
    PointToken public immutable pointToken;

    uint256 public constant LOCK_DURATION = 365 days;
    uint256 public constant TRANSFER_FEE = 1;
    uint256 public constant BUY_FEE = 5;
    uint256 public constant SELL_FEE = 2;
    uint256 public constant REGISTRATION_FEE = 5; // Registration fee percentage
    uint256 public constant DIVIDE = 100;
    bool public swapOpenForAll; // When true, anyone can swap; otherwise only active users may swap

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

    uint256 public constant MONTH_SECONDS = 2 minutes; //@
    uint256 public constant MAX_REWARD_BP = 20000; // 200% in basis points
    uint256 public rewardRateBP = 1000; // e.g. 10% per month => 1,000 bp

    uint256[5] private levelThresholds = [2, 5, 10, 15, 20];
    uint256[20] private rewardPercentages = [10, 10, 10, 5, 5, 5, 5, 5, 3, 2, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1]; //@

    uint256[5] private stakeRewards = [3, 5, 6, 7, 10];

    address[] internal userAddresses;
    uint256 public immutable startingDate;
    uint256 public totalUsers;

    // Address that actually holds all staked funds and supplies rewards
    address public supportiveWallet;
    bool public claimOpen;

    // Mappings
    mapping(address => Lock[]) public locks;
    mapping(address => User) public userInfo;
    mapping(string => address) public usernameToAddressMapping;
    mapping(address => Stake[]) internal userStakes;
    mapping(address => uint256) public stakerEarnings;

    // =============================================================
    //                           MODIFIERS
    // =============================================================

    /// @notice Validates swap pre-conditions.
    modifier validateSwap(address receiver) {
        _validateAddress(receiver);
        _ensureSwapOpen();
        _;
    }

    /// @notice Validates registration pre-conditions.
    modifier validateRegistration(
        address _user,
        address _referrer,
        uint256 registrationAmount,
        string memory username,
        Plan plan
    ) {
        _validateAddress(_user);
        if (plan == Plan.STAKE) {
            require(registrationAmount >= LEVEL1_ENTRANCE_STAKE, "Cannot stake less than level 1 entrance");
            require(!paused(), "EnforcedPause");
        } else {
            require(registrationAmount >= LEVEL1_ENTRANCE, "Insufficient Amount");
        }
        // Allow referrer to be the zero address (will be set to owner below)
        require(userInfo[_referrer].userAddress != address(0), "Referrer Does Not Exist");
        require(userInfo[_user].userAddress == address(0), "User Already Exists");
        require(usernameToAddressMapping[username] == address(0), "Username Already Exists");
        _;
    }

    // =============================================================
    //                         CONSTRUCTOR
    // =============================================================

    constructor(address _initialOwner, address _daiAddress, address _supportiveWallet)
        ERC20("Fravashicoin", "FRV")
        Ownable(_initialOwner)
    {
        dai = IERC20(_daiAddress);
        pointToken = new PointToken();
        supportiveWallet = _supportiveWallet;

        // Initialize owner's user record.
        userInfo[_initialOwner] = User({
            userAddress: _initialOwner,
            username: "Unity", //@
            referrer: address(0),
            referrerUsername: "",
            firstDirect: address(0),
            registrationTime: block.timestamp,
            unlockedLevels: 20,
            registerAmount: 0,
            entryAmount: LEVEL5_ENTRANCE,
            firstDirectLockAmount: 0,
            directs: 0,
            totalReward: 0,
            credit: 0,
            plan: Plan.TOKEN
        });
        usernameToAddressMapping["Fravashicoin"] = _initialOwner;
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

    /// @notice Registers a new user.
    function register(address _user, address _referrer, uint256 registrationAmount, string memory username, Plan plan)
        external
        validateRegistration(_user, _referrer, registrationAmount, username, plan)
    {
        userInfo[msg.sender].entryAmount = registrationAmount;

        uint256 amountToTransfer = registrationAmount;
        if (plan == Plan.TOKEN) {
            uint256 priceBeforeAction = price();
            uint256 fee = (registrationAmount * REGISTRATION_FEE) / 100;
            amountToTransfer += fee;
            daiLiquidity += fee;
            dai.safeTransferFrom(msg.sender, address(this), amountToTransfer);
            if (userInfo[_referrer].directs == 0) {
                userInfo[_referrer].firstDirect = _user;
                _handleFirstReferralAction(_user, _referrer, plan);
            } else {
                _distributeRewards(_user, _referrer, registrationAmount);
            }
            _mintTokenEquivalent(_user, registrationAmount, priceBeforeAction);
        } else if (plan == Plan.POINT) {
            dai.safeTransferFrom(msg.sender, address(this), amountToTransfer);

            if (userInfo[_referrer].directs == 0) {
                userInfo[_referrer].firstDirect = _user;
                _handleFirstReferralAction(_user, _referrer, plan);
            } else {
                _distributeRewards(_user, _referrer, registrationAmount);
            }
            _mintPointTokens(_user, registrationAmount);
        } else {
            uint256 amountToDistribute = (registrationAmount * 25) / 100;
            dai.safeTransferFrom(msg.sender, supportiveWallet, registrationAmount - amountToDistribute);
            dai.safeTransferFrom(msg.sender, address(this), amountToDistribute);
            _distributeRewardsStake(msg.sender, _referrer, amountToDistribute);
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
        }

        User storage newUser = userInfo[_user];
        newUser.registerAmount = registrationAmount;
        newUser.registrationTime = block.timestamp;
        newUser.unlockedLevels = 2;
        newUser.username = username;
        newUser.userAddress = _user;
        newUser.referrer = _referrer;
        newUser.referrerUsername = userInfo[_referrer].username;
        newUser.plan = plan;
        usernameToAddressMapping[username] = _user;

        userInfo[_referrer].directs++;
        userInfo[_referrer].unlockedLevels = _getUnlockedLevels(_referrer);

        totalUsers++;
        userAddresses.push(_user);

        emit Register(_user, _referrer, registrationAmount, username);
    }

    /// @notice Upgrades a user's plan.
    function upgradePlan(uint256 upgradeAmount) external {
        User storage user = userInfo[msg.sender];

        require(upgradeAmount >= 10e18, "Upgrade amount must be at least $10");
        require(user.userAddress != address(0), "Not a user");

        uint256 priceBeforeAction = price();
        user.entryAmount += upgradeAmount;
        user.unlockedLevels = _getUnlockedLevels(msg.sender);

        _processUpgradePayment(user, upgradeAmount, priceBeforeAction);
        _processReferrerReward(user, upgradeAmount);

        emit UpgradePlan(msg.sender, upgradeAmount);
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

    /// @notice User locks DAI into the supportive wallet as a stake
    function stakeMore(uint256 daiAmount) external whenNotPaused {
        require(daiAmount >= LEVEL1_ENTRANCE_STAKE, "Cannot stake less than level 1 entrance");

        uint256 stakeCredit = userInfo[msg.sender].credit;
        if (stakeCredit < daiAmount) {
            dai.safeTransferFrom(msg.sender, address(this), daiAmount - stakeCredit);
            userInfo[msg.sender].credit = 0;
        } else {
            userInfo[msg.sender].credit -= daiAmount;
        }
        uint256 amountToDistribute = (daiAmount * 25) / 100;
        dai.safeTransfer(supportiveWallet, daiAmount - amountToDistribute);

        userInfo[msg.sender].entryAmount += daiAmount;
        userInfo[msg.sender].unlockedLevels = _getUnlockedLevels(msg.sender);

        _distributeRewardsStake(msg.sender, userInfo[msg.sender].referrer, amountToDistribute);

        // record new stake
        userStakes[msg.sender].push(
            Stake({amount: daiAmount, startTimestamp: block.timestamp, lastClaim: block.timestamp, rewardClaimed: 0})
        );
    }

    /// @notice Claim any rewards that have unlocked as of the first of the current month
    function claimRewards() external {
        require(claimOpen, "Claimimg is not available yet");
        uint256 toPay;
        Stake[] storage stakes = userStakes[msg.sender];
        for (uint256 i; i < stakes.length; ++i) {
            Stake storage s = stakes[i];
            if (block.timestamp - s.lastClaim > MONTH_SECONDS) {
                uint256 reward = _calculateRewardStake(s.amount);
                toPay += reward;
                s.rewardClaimed += reward;
                s.lastClaim = block.timestamp;
                stakerEarnings[msg.sender] += reward;
                if (s.rewardClaimed >= s.amount * 2) {
                    toPay -= (s.rewardClaimed - s.amount * 2);
                    userInfo[msg.sender].entryAmount -= s.amount;
                    stakes[i] = stakes[stakes.length - 1];
                    stakes.pop();
                }
            }
        }

        require(toPay > 0, "Nothing to claim");
        // pull rewards from supportive wallet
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

    /// @notice Handles the first referral reward action.
    function _handleFirstReferralAction(address userAddr, address referrerAddr, Plan plan) internal {
        uint256 userRegistrationAmount = userInfo[userAddr].entryAmount;
        uint256 referrerRegistrationAmount = userInfo[referrerAddr].entryAmount;
        if (referrerRegistrationAmount >= userRegistrationAmount) {
            uint256 ownerShare = userRegistrationAmount * (plan == Plan.TOKEN ? 10 : 20) / 100;
            dai.safeTransfer(owner(), ownerShare);
            dai.safeTransfer(referrerAddr, userRegistrationAmount - ownerShare);
            userInfo[referrerAddr].totalReward += (userRegistrationAmount - ownerShare);
        } else {
            uint256 ownerShare1 = referrerRegistrationAmount * (plan == Plan.TOKEN ? 10 : 20) / 100;
            dai.safeTransfer(referrerAddr, referrerRegistrationAmount - ownerShare1);
            userInfo[referrerAddr].totalReward += (userRegistrationAmount - ownerShare1);
            uint256 diff = (userRegistrationAmount - referrerRegistrationAmount);
            uint256 ownerShare2 =
                (userRegistrationAmount - referrerRegistrationAmount) * (plan == Plan.TOKEN ? 10 : 20) / 100;
            dai.safeTransfer(owner(), ownerShare1 + ownerShare2);
            userInfo[referrerAddr].firstDirectLockAmount += (diff - ownerShare2);
        }
    }

    /// @notice Handles the first referral reward action.
    function _handleFirstReferralUpgrade(User memory user, address referrerAddr, uint256 amountToUpgrade) internal {
        User storage referrer = userInfo[referrerAddr];
        Plan plan = user.plan;
        if (referrer.entryAmount >= user.entryAmount) {
            uint256 ownerShare = amountToUpgrade * (plan == Plan.TOKEN ? 10 : 20) / 100;
            dai.safeTransfer(referrer.userAddress, amountToUpgrade - ownerShare);
            dai.safeTransfer(owner(), ownerShare);
            userInfo[referrer.userAddress].totalReward += (amountToUpgrade - ownerShare);
        } else {
            if (user.entryAmount - amountToUpgrade >= referrer.entryAmount) {
                uint256 ownerShare = amountToUpgrade * (plan == Plan.TOKEN ? 10 : 20) / 100;
                dai.safeTransfer(owner(), ownerShare);
                referrer.firstDirectLockAmount += (amountToUpgrade - ownerShare);
            } else {
                uint256 diff = user.entryAmount - referrer.entryAmount;
                uint256 amountToSend = amountToUpgrade - diff;
                uint256 ownerShare1 = amountToSend * (plan == Plan.TOKEN ? 10 : 20) / 100;
                uint256 ownerShare2 = diff * (plan == Plan.TOKEN ? 10 : 20) / 100;
                dai.safeTransfer(referrer.userAddress, amountToSend - ownerShare1);
                dai.safeTransfer(owner(), ownerShare1 + ownerShare2);
                userInfo[referrer.userAddress].totalReward += amountToSend - ownerShare1;
                referrer.firstDirectLockAmount += (diff - ownerShare2);
            }
        }
    }

    /// @notice Distributes rewards across referral levels.
    function _distributeRewards(address currentUserAddr, address currentReferrerAddr, uint256 amount) internal {
        uint256 totalTrasfered;
        for (uint256 i = 0; i < 20; i++) {
            if (currentUserAddr != owner()) {
                if (userInfo[currentReferrerAddr].unlockedLevels >= i + 1) {
                    totalTrasfered += _transferReward(currentReferrerAddr, amount, i);
                }
            } else {
                break;
            }
            currentUserAddr = currentReferrerAddr;
            currentReferrerAddr = userInfo[currentReferrerAddr].referrer;
        }
        dai.transfer(owner(), amount - totalTrasfered);
    }

    /// @notice Distributes rewards across referral levels.
    function _distributeRewardsStake(address currentUserAddr, address currentReferrerAddr, uint256 amount) internal {
        uint256 totalTrasfered;
        for (uint256 i = 0; i < 20; i++) {
            if (currentUserAddr != owner()) {
                if (
                    userInfo[currentReferrerAddr].unlockedLevels >= i + 1
                        && userInfo[currentReferrerAddr].plan == Plan.STAKE
                ) {
                    totalTrasfered += _transferReward(currentReferrerAddr, amount, i);
                }
            } else {
                break;
            }
            currentUserAddr = currentReferrerAddr;
            currentReferrerAddr = userInfo[currentReferrerAddr].referrer;
        }
        dai.transfer(owner(), amount - totalTrasfered);
    }

    /// @notice Transfers reward to a specific referral level.
    function _transferReward(address receiver, uint256 amount, uint256 level) internal returns (uint256) {
        (uint256 amountToSend, uint256 amountToProvideLiquidity, uint256 credit) =
            _calculateRewardAmounts(amount, level, userInfo[receiver].plan);
        dai.safeTransfer(receiver, amountToSend);
        daiLiquidity += amountToProvideLiquidity;
        userInfo[receiver].credit += credit;
        userInfo[receiver].totalReward += amountToSend;
        return amountToSend + amountToProvideLiquidity + credit;
    }

    /// @notice Calculates the reward breakdown.
    function _calculateRewardAmounts(uint256 amount, uint256 level, Plan plan)
        internal
        view
        returns (uint256 send, uint256 liquidity, uint256 credit)
    {
        uint256 amountOwned = (amount * rewardPercentages[level]) / 100;

        if (plan == Plan.TOKEN) {
            send = (amountOwned * 80) / 100;
            liquidity = (amountOwned * 10) / 100;
            credit = (amountOwned * 10) / 100;
        } else if (plan == Plan.POINT) {
            send = (amountOwned * 95) / 100;
            credit = (amountOwned * 5) / 100;
        } else {
            send = (amountOwned * 90) / 100;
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

    /// @notice Transfers remaining rewards to the owner.
    function _transferRemainingRewards(uint256 index, uint256 amount) internal {
        uint256 remainingRewards = 0;
        for (; index < 20; index++) {
            remainingRewards += (amount * rewardPercentages[index]) / 100;
        }
        dai.safeTransfer(owner(), remainingRewards);
    }

    /// @notice Mints FRV tokens equivalent to the provided dai amount.
    function _mintTokenEquivalent(address userAddr, uint256 entryDAI, uint256 priceBeforeAction) internal {
        uint256 frvEquivalent = (entryDAI * PRICE_DECIMALS) / priceBeforeAction;
        locks[userAddr].push(Lock({amount: frvEquivalent, releaseTime: block.timestamp + LOCK_DURATION}));
    }

    function _mintPointTokens(address userAddr, uint256 entryDAI) internal {
        pointToken.mint(userAddr, entryDAI);
    }

    /// @notice Determines unlocked levels based on entry amount and number of directs.
    function _getUnlockedLevels(address _user) internal view returns (uint256) {
        User memory user = userInfo[_user];
        uint256 amount = user.entryAmount;
        uint256 directs = user.directs;

        if (user.plan == Plan.STAKE) {
            // Level 1: default unlocked
            if (directs == 0 || amount < LEVEL2_ENTRANCE_STAKE) {
                return levelThresholds[0];
            }

            // Level 2
            if (amount < LEVEL3_ENTRANCE_STAKE) {
                return levelThresholds[1];
            }

            // Level 3
            if (amount < LEVEL4_ENTRANCE_STAKE) {
                if (directs >= 2) {
                    return levelThresholds[2];
                }
                // directs == 1
                return levelThresholds[1];
            }

            // Level 4
            if (amount < LEVEL5_ENTRANCE_STAKE) {
                if (directs >= 3) {
                    return levelThresholds[3];
                } else if (directs == 2) {
                    return levelThresholds[2];
                }
                // directs == 1
                return levelThresholds[1];
            }

            // Level 5: amount >= LEVEL5_ENTRANCE
            if (directs >= 4) {
                return levelThresholds[4];
            } else if (directs == 3) {
                return levelThresholds[3];
            } else if (directs == 2) {
                return levelThresholds[2];
            }
            // directs == 1
            return levelThresholds[1];
        } else {
            // Level 1: default unlocked
            if (directs == 0 || amount < LEVEL2_ENTRANCE) {
                return levelThresholds[0];
            }

            // Level 2
            if (amount < LEVEL3_ENTRANCE) {
                return levelThresholds[1];
            }

            // Level 3
            if (amount < LEVEL4_ENTRANCE) {
                if (directs >= 2) {
                    return levelThresholds[2];
                }
                // directs == 1
                return levelThresholds[1];
            }

            // Level 4
            if (amount < LEVEL5_ENTRANCE) {
                if (directs >= 3) {
                    return levelThresholds[3];
                } else if (directs == 2) {
                    return levelThresholds[2];
                }
                // directs == 1
                return levelThresholds[1];
            }

            // Level 5: amount >= LEVEL5_ENTRANCE
            if (directs >= 4) {
                return levelThresholds[4];
            } else if (directs == 3) {
                return levelThresholds[3];
            } else if (directs == 2) {
                return levelThresholds[2];
            }
            // directs == 1
            return levelThresholds[1];
        }
    }

    // =============================================================
    //                     UPGRADE & PAYMENT HELPERS
    // =============================================================

    function _processUpgradePayment(User storage user, uint256 upgradeAmount, uint256 priceBeforeAction) internal {
        uint256 amountWithFee = (upgradeAmount * (DIVIDE + REGISTRATION_FEE)) / DIVIDE;
        uint256 fee = (upgradeAmount * REGISTRATION_FEE) / DIVIDE;
        daiLiquidity += fee;

        if (amountWithFee > user.firstDirectLockAmount) {
            uint256 diff = amountWithFee - user.firstDirectLockAmount;
            if (diff > user.credit) {
                uint256 amountToTransfer = diff - user.credit;
                user.credit = 0;

                if (amountToTransfer > fee) {
                    if (user.plan == Plan.TOKEN) {
                        _mintTokenEquivalent(user.userAddress, amountToTransfer - fee, priceBeforeAction);
                    } else {
                        _mintPointTokens(user.userAddress, amountToTransfer - fee);
                    }
                }
                dai.safeTransferFrom(user.userAddress, address(this), amountToTransfer);
            } else {
                user.credit -= diff;
            }
            user.firstDirectLockAmount = 0;
        } else {
            user.firstDirectLockAmount -= amountWithFee;
        }
    }

    function _processReferrerReward(User storage user, uint256 upgradeAmount) internal {
        if (userInfo[user.referrer].firstDirect == user.userAddress) {
            _handleFirstReferralUpgrade(user, user.referrer, upgradeAmount);
        } else {
            _distributeRewards(msg.sender, user.referrer, upgradeAmount);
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
        for (uint256 i; i < userStakes[user].length; ++i) {
            Stake memory s = userStakes[user][i];
            if (block.timestamp - s.lastClaim > MONTH_SECONDS) {
                total += _calculateRewardStake(s.amount);
            }
        }
        return total;
    }

    function getUserStakes(address user) public view returns (Stake[] memory) {
        return userStakes[user];
    }

    // =============================================================
    //                    INTERNAL VALIDATION UTILS
    // =============================================================

    /// @notice Ensures the swap pre-condition based on registration status.
    function _ensureSwapOpen() internal view {
        if (!swapOpenForAll) {
            require(userInfo[msg.sender].plan == Plan.TOKEN, "Only users can swap tokens");
        }
    }

    /// @notice Validates that an address is not the zero address.
    function _validateAddress(address receiver) internal pure {
        require(receiver != address(0), "Invalid Receiver");
    }
}
