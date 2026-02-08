// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/// @title DeadmanSwitch — Auto-transfer assets if owner doesn't check in
interface IERC20 {
    function transfer(address to, uint256 amount) external returns (bool);
    function balanceOf(address) external view returns (uint256);
}

contract DeadmanSwitch {
    address public owner;
    address public beneficiary;
    uint256 public inactivityPeriod;
    uint256 public lastCheckIn;
    bool public triggered;

    address[] public registeredTokens;
    mapping(address => bool) public isRegistered;

    event CheckIn(uint256 timestamp);
    event Triggered(address indexed beneficiary, uint256 ethAmount);
    event TokenClaimed(address indexed token, address indexed beneficiary, uint256 amount);
    event BeneficiarySet(address indexed beneficiary);
    event InactivityPeriodSet(uint256 period);
    event TokenRegistered(address indexed token);

    modifier onlyOwner() { require(msg.sender == owner, "not owner"); _; }
    modifier notTriggered() { require(!triggered, "already triggered"); _; }

    constructor(address _beneficiary, uint256 _inactivityPeriod) {
        require(_beneficiary != address(0), "zero beneficiary");
        require(_inactivityPeriod >= 1 days, "period too short");
        require(_inactivityPeriod <= 365 days, "period too long");
        owner = msg.sender;
        beneficiary = _beneficiary;
        inactivityPeriod = _inactivityPeriod;
        lastCheckIn = block.timestamp;
    }

    receive() external payable {}

    function checkIn() external onlyOwner notTriggered {
        lastCheckIn = block.timestamp;
        emit CheckIn(block.timestamp);
    }

    function trigger() external notTriggered {
        require(block.timestamp >= lastCheckIn + inactivityPeriod, "not expired");
        triggered = true;

        uint256 eth = address(this).balance;
        if (eth > 0) {
            (bool ok,) = beneficiary.call{value: eth}("");
            require(ok, "ETH transfer failed");
        }
        emit Triggered(beneficiary, eth);
    }

    function claimToken(address _token) external {
        require(triggered, "not triggered");
        require(msg.sender == beneficiary, "not beneficiary");
        uint256 bal = IERC20(_token).balanceOf(address(this));
        require(bal > 0, "no balance");
        require(IERC20(_token).transfer(beneficiary, bal), "transfer failed");
        emit TokenClaimed(_token, beneficiary, bal);
    }

    function claimAllTokens() external {
        require(triggered, "not triggered");
        require(msg.sender == beneficiary, "not beneficiary");
        for (uint256 i; i < registeredTokens.length; i++) {
            uint256 bal = IERC20(registeredTokens[i]).balanceOf(address(this));
            if (bal > 0) {
                IERC20(registeredTokens[i]).transfer(beneficiary, bal);
                emit TokenClaimed(registeredTokens[i], beneficiary, bal);
            }
        }
    }

    function registerToken(address _token) external onlyOwner {
        require(_token != address(0), "zero token");
        require(!isRegistered[_token], "already registered");
        isRegistered[_token] = true;
        registeredTokens.push(_token);
        emit TokenRegistered(_token);
    }

    function setBeneficiary(address _b) external onlyOwner notTriggered {
        require(_b != address(0), "zero beneficiary");
        beneficiary = _b;
        emit BeneficiarySet(_b);
    }

    function setInactivityPeriod(uint256 _p) external onlyOwner notTriggered {
        require(_p >= 1 days, "period too short");
        require(_p <= 365 days, "period too long");
        inactivityPeriod = _p;
        emit InactivityPeriodSet(_p);
    }

    function timeUntilTrigger() external view returns (uint256) {
        if (triggered) return 0;
        uint256 deadline = lastCheckIn + inactivityPeriod;
        if (block.timestamp >= deadline) return 0;
        return deadline - block.timestamp;
    }

    function registeredTokenCount() external view returns (uint256) {
        return registeredTokens.length;
    }
}
