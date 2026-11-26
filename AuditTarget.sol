// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

// NT547 - Lab 06 - MSSV 23520190.
// Patched version for the Triage & Fix task. Do not deploy to mainnet.
contract TipJar_0190 {
    address public owner;
    mapping(address => uint256) public stakes;
    mapping(address => bool) public trustedTargets;

    event Deposited(address indexed who, uint256 amount);
    event OwnerChanged(address indexed previousOwner, address indexed newOwner);
    event RewardSent(address indexed recipient, uint256 amount);
    event TrustedTargetUpdated(address indexed target, bool trusted);
    event Executed(address indexed target, bytes32 indexed dataHash);
    event BatchCredited(address indexed caller, uint256 totalAmount, uint256 receiverCount);

    modifier onlyOwner() {
        require(msg.sender == owner, "not owner");
        _;
    }

    constructor() {
        owner = msg.sender;
    }

    function deposit() external payable {
        stakes[msg.sender] += msg.value;
        emit Deposited(msg.sender, msg.value);
    }

    // Deposits are treated as tips/contributions; this owner-only function
    // withdraws contract ETH and does not represent a user stake redemption.
    function ownerWithdraw(uint256 amount) external onlyOwner {
        require(amount > 0, "zero amount");
        require(amount <= address(this).balance, "insufficient balance");

        (bool ok, ) = payable(owner).call{value: amount}("");
        require(ok, "withdraw failed");
    }

    function weekdayIndex() external view returns (uint256) {
        // Timestamp is used only to derive a calendar/display value.
        // It does not drive randomness, authorization, rewards, or state changes.
        // slither-disable-next-line weak-prng
        return (block.timestamp / 1 days + 4) % 7;
    }

    // A destination must be explicitly trusted by the owner before execution.
    function setTrustedTarget(address target, bool trusted) external onlyOwner {
        require(target != address(0), "zero target");
        require(target != address(this), "self target");
        if (trusted) {
            require(target.code.length > 0, "target has no code");
        }
        trustedTargets[target] = trusted;
        emit TrustedTargetUpdated(target, trusted);
    }

    // Use CALL, not DELEGATECALL: target code must never execute in this
    // contract's storage context. The target is also restricted by an allowlist.
    function execute(address target, bytes calldata data)
        external
        onlyOwner
        returns (bytes memory returnData)
    {
        require(trustedTargets[target], "untrusted target");
        require(target.code.length > 0, "target has no code");

        (bool ok, bytes memory result) = target.call(data);
        if (!ok) {
            assembly {
                revert(add(result, 0x20), mload(result))
            }
        }

        emit Executed(target, keccak256(data));
        return result;
    }

    function sendReward(address payable to, uint256 amount) external onlyOwner {
        require(to != address(0), "zero recipient");
        require(to != address(this), "self recipient");
        require(amount > 0, "zero amount");
        require(amount <= address(this).balance, "insufficient balance");

        (bool ok, ) = to.call{value: amount}("");
        require(ok, "reward transfer failed");
        emit RewardSent(to, amount);
    }

    function zeroBalance() external view returns (bool) {
        // This intentionally tests exact zero; it is not a threshold check.
        // The view result is not used for authorization or settlement.
        // slither-disable-next-line incorrect-equality
        return address(this).balance == 0;
    }

    function changeOwner(address newOwner) external onlyOwner {
        require(newOwner != address(0), "zero owner");
        require(newOwner != address(this), "self owner");
        require(newOwner != owner, "already owner");

        address previousOwner = owner;
        owner = newOwner;
        emit OwnerChanged(previousOwner, newOwner);
    }

    // Each receiver is credited only with its explicit amount. The sum must
    // exactly match ETH received in this transaction.
    function batchCredit(address[] calldata receivers, uint256[] calldata amounts)
        external
        payable
    {
        uint256 length = receivers.length;
        require(length > 0, "empty receivers");
        require(length == amounts.length, "length mismatch");

        uint256 totalAmount = 0;
        for (uint256 i = 0; i < length; i++) {
            require(receivers[i] != address(0), "zero receiver");
            require(amounts[i] > 0, "zero credit");
            totalAmount += amounts[i];
        }
        require(totalAmount == msg.value, "value mismatch");

        for (uint256 i = 0; i < length; i++) {
            stakes[receivers[i]] += amounts[i];
        }

        emit BatchCredited(msg.sender, totalAmount, length);
    }
}
