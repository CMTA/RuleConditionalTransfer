/** @type import('hardhat/config').HardhatUserConfig */
require("@nomicfoundation/hardhat-toolbox");
// Reads the remappings and the source folder from Foundry: `forge` must be installed
require("@nomicfoundation/hardhat-foundry");
require("solidity-docgen");

module.exports = {
  solidity: {
    version: "0.8.39",
    settings: {
      optimizer: {
        enabled: true,
        runs: 200,
      },
      evmVersion: "osaka",
    },
  },
};
