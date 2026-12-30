const { expect } = require("chai");
const { ethers } = require("hardhat");

const OPTIONS = {
  issuance: { authorizedMintWithoutApproval: true, authorizedBurnWithoutApproval: true },
  timeLimit: { timeLimitToApprove: 7 * 86400, timeLimitToTransfer: 30 * 86400 },
  automaticApproval: { isActivate: false, timeLimitBeforeAutomaticApproval: 0 },
  automaticTransfer: { isActivate: false, cmtat: ethers.ZeroAddress },
};

// The behavior is tested with Foundry: this file checks that the contracts compile and deploy with Hardhat
describe("Hardhat smoke test", function () {
  for (const name of ["RuleConditionalTransfer", "RuleConditionalTransferOwnable2Step"]) {
    it(`compiles, deploys and uses ${name}`, async function () {
      const [admin, holder, recipient, engine] = await ethers.getSigners();
      const rule = await ethers.deployContract(name, [admin.address, ethers.ZeroAddress, engine.address, OPTIONS]);
      expect(await rule.version()).to.equal("0.3.0");

      await rule.connect(holder).createTransferRequest(recipient.address, 10);
      expect(await rule.detectTransferRestriction(holder.address, recipient.address, 10)).to.equal(46n);
      await rule.connect(admin).approveTransferRequestWithId(0, true);
      expect(await rule.canTransfer(holder.address, recipient.address, 10)).to.equal(true);

      const transferred = rule.connect(engine)["transferred(address,address,uint256)"];
      await expect(transferred(holder.address, recipient.address, 10)).to.emit(rule, "transferProcessed");
      await expect(transferred(holder.address, recipient.address, 10)).to.be.revertedWithCustomError(
        rule,
        "RuleConditionalTransfer_InvalidTransfer"
      );
    });
  }
});
