"use client";

import { HugeiconsIcon } from "@hugeicons/react";
import { Alert02Icon, Mail01Icon } from "@hugeicons/core-free-icons";
import Image from "next/image";
import { useState } from "react";
import { cryptoSupport, wallets } from "../../data/support";
import { cn } from "../../lib/cn";
import { CopyButton } from "../ui/copy-button";
import { choiceStyle, focusRing } from "./choice";

const { unlisted } = cryptoSupport;
const mailto = `mailto:${unlisted.email}?subject=${encodeURIComponent(unlisted.subject)}`;

// Inline-blocks wrap between groups yet copy as one unbroken string.
function groupsOfFour(address: string): string[] {
  return address.match(/.{1,4}/g) ?? [];
}

export function CryptoPanel() {
  const [wallet, setWallet] = useState(wallets[0]);

  return (
    <>
      <fieldset>
        <legend className="sr-only">Network</legend>
        <div className="grid grid-cols-5 gap-2">
          {wallets.map((option) => (
            <label
              key={option.id}
              className={cn(
                "flex h-12 cursor-pointer flex-col items-center justify-center gap-1.5 rounded-xl px-1 text-caption font-medium sm:h-19",
                focusRing,
                choiceStyle(option === wallet),
              )}
            >
              <input
                type="radio"
                name="network"
                value={option.id}
                checked={option === wallet}
                onChange={() => setWallet(option)}
                className="sr-only"
              />
              <Image
                src={`/wallets/${option.id}.svg`}
                alt=""
                width={26}
                height={26}
                className="size-6.5"
              />
              <span className="max-w-full truncate max-sm:sr-only">
                {option.label}
              </span>
            </label>
          ))}
        </div>
      </fieldset>

      <div className="mt-5 grid items-end gap-5 sm:grid-cols-[150px_minmax(0,1fr)]">
        {/* Every code is in the page from the start, so switching networks never waits on one. */}
        <div className="mx-auto w-full max-w-40 sm:max-w-none">
          {wallets.map((option) => (
            <Image
              key={option.id}
              src={`/wallets/${option.id}-qr.svg`}
              alt={`QR code for the ${option.network} address`}
              width={150}
              height={150}
              hidden={option !== wallet}
              className="aspect-square w-full rounded-xl shadow-line"
            />
          ))}
        </div>

        <div className="min-w-0">
          <p className="font-mono text-eyebrow uppercase text-fg-muted">
            {wallet.network} address
          </p>
          <div className="mt-2 flex items-start gap-3 rounded-xl bg-well py-2.5 pr-2 pl-4">
            <p className="min-w-0 flex-1 select-all py-0.5 font-mono text-small leading-relaxed text-fg">
              {groupsOfFour(wallet.address).map((group, index) => (
                <span key={index} className="mr-[0.6ch] inline-block last:mr-0">
                  {group}
                </span>
              ))}
            </p>
            <CopyButton
              key={wallet.id}
              text={wallet.address}
              subject={`${wallet.network} address`}
              className="shrink-0 rounded-lg text-fg shadow-line hover:shadow-line-hover"
            />
          </div>
          <p className="mt-3 flex gap-2 text-caption text-fg-muted">
            <HugeiconsIcon
              icon={Alert02Icon}
              size={14}
              className="mt-0.5 shrink-0 text-fg-subtle"
              aria-hidden="true"
            />
            {cryptoSupport.warning(wallet.network)}
          </p>
        </div>
      </div>

      <div className="mt-auto pt-5">
        <p className="flex gap-2.5 border-t border-border pt-4 text-small text-fg-muted">
          <HugeiconsIcon
            icon={Mail01Icon}
            size={16}
            className="mt-1 shrink-0"
            aria-hidden="true"
          />
          <span>
            {unlisted.lead}{" "}
            <a
              href={mailto}
              className="font-medium text-fg underline decoration-border-strong underline-offset-4 transition-colors hover:decoration-fg"
            >
              {unlisted.email}
            </a>
            .
          </span>
        </p>
      </div>
    </>
  );
}
