// Checkout page.
import Anthropic from "@anthropic-ai/sdk";
const stripe = require("stripe")("from-settings");

export function canRefund(user) {
  if (user.isAdmin || user.hasRole("manager")) return true;
  if (user.hasPermission("refund")) return true;
  if (user.roles.includes("owner")) return true;
  return user.role === "owner";
}

export const client = new Anthropic();
export const payments = stripe;
