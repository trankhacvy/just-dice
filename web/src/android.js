// The chain client of the Android app. Wallet apps answer through Mobile Wallet Adapter.
import {
  createDefaultAuthorizationCache, createDefaultChainSelector, registerMwa,
} from "@solana-mobile/wallet-standard-mobile";

registerMwa({
  appIdentity: { name: "Dice Duel", uri: window.DUEL_SITE, icon: "index.icon.png" },
  authorizationCache: createDefaultAuthorizationCache(),
  chains: ["solana:devnet"],
  chainSelector: createDefaultChainSelector(),
  onWalletNotFound: async () => {
    throw new Error("No wallet app on this phone");
  },
});

import("./main.js");
