// The chain client of the Android app. Wallet apps answer through Mobile Wallet Adapter.
import {
  createDefaultAuthorizationCache, createDefaultChainSelector, registerMwa,
} from "@solana-mobile/wallet-standard-mobile";
import { watchWalletSocket } from "./wallet-app.js";

watchWalletSocket();
registerMwa({
  appIdentity: { name: "Dice Duel", uri: window.DUEL_SITE, icon: "index.icon.png" },
  authorizationCache: createDefaultAuthorizationCache(),
  chains: ["solana:devnet"],
  chainSelector: createDefaultChainSelector(),
  // The library then throws, and the game shows it.
  onWalletNotFound: async () => {},
});

import("./main.js");
