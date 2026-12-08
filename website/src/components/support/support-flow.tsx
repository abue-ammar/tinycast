"use client";

import { HugeiconsIcon, type IconSvgElement } from "@hugeicons/react";
import { BitcoinIcon, CreditCardIcon } from "@hugeicons/core-free-icons";
import { useEffect, useState, type ReactNode } from "react";
import { methods, type Method, type Plan } from "../../data/support";
import { cn } from "../../lib/cn";
import { CheckoutPanel } from "./checkout-panel";
import { CryptoPanel } from "./crypto-panel";
import { ThankYou } from "./thank-you";

const THANKS_PARAM = "thanks";
const METHOD_PARAM = "method";

const methodIcons: Record<Method, IconSvgElement> = {
  crypto: BitcoinIcon,
  card: CreditCardIcon,
};

function parsePlan(value: string | null): Plan | null {
  return value === "monthly" || value === "one-time" ? value : null;
}

function parseMethod(value: string | null): Method | null {
  return methods.find((method) => method.id === value)?.id ?? null;
}

function MethodTabs({
  value,
  onChange,
}: {
  value: Method;
  onChange: (method: Method) => void;
}) {
  return (
    <fieldset className="px-3 pt-3 sm:px-4 sm:pt-4">
      <legend className="sr-only">Payment method</legend>
      <div className="flex gap-1 rounded-xl bg-well p-1">
        {methods.map((method) => {
          const isSelected = method.id === value;
          return (
            <label
              key={method.id}
              className={cn(
                "flex h-9 flex-1 cursor-pointer items-center justify-center gap-2 rounded-lg text-small font-medium transition-colors",
                "has-focus-visible:outline-2 has-focus-visible:outline-offset-2 has-focus-visible:outline-violet-bright",
                isSelected
                  ? "bg-raised text-fg shadow-raised"
                  : "text-fg-muted hover:text-fg",
              )}
            >
              <input
                type="radio"
                name="method"
                value={method.id}
                checked={isSelected}
                onChange={() => onChange(method.id)}
                className="sr-only"
              />
              <HugeiconsIcon
                icon={methodIcons[method.id]}
                size={16}
                aria-hidden="true"
              />
              {method.label}
            </label>
          );
        })}
      </div>
    </fieldset>
  );
}

// Both panels share one grid cell, so on wider screens the card keeps the taller one's height.
function MethodPanel({
  isActive,
  children,
}: {
  isActive: boolean;
  children: ReactNode;
}) {
  return (
    <div
      inert={!isActive}
      className={cn(
        "flex flex-col [grid-area:1/1]",
        !isActive && "invisible max-sm:hidden",
      )}
    >
      {children}
    </div>
  );
}

type Props = {
  intro: ReactNode;
};

export function SupportFlow({ intro }: Props) {
  const [returned, setReturned] = useState<Plan | null>(null);
  const [method, setMethod] = useState<Method>("card");

  // Polar's return adds ?thanks=<plan>; drop it so a reload shows the card again.
  useEffect(() => {
    const url = new URL(window.location.href);
    const plan = parsePlan(url.searchParams.get(THANKS_PARAM));
    if (!plan) return;
    url.searchParams.delete(THANKS_PARAM);
    window.history.replaceState(window.history.state, "", url);
    // eslint-disable-next-line react-hooks/set-state-in-effect -- URL is only readable after hydration
    setReturned(plan);
  }, []);

  useEffect(() => {
    const linked = parseMethod(
      new URL(window.location.href).searchParams.get(METHOD_PARAM),
    );
    // eslint-disable-next-line react-hooks/set-state-in-effect -- URL is only readable after hydration
    if (linked) setMethod(linked);
  }, []);

  return (
    <div className="grid items-start gap-10 lg:grid-cols-[minmax(0,1fr)_580px] lg:gap-20">
      {intro}
      <div className="rise relative" style={{ animationDelay: "120ms" }}>
        <div className="relative lg:sticky lg:top-20">
          {returned ? (
            <ThankYou plan={returned} />
          ) : (
            <div className="rounded-2xl border border-border bg-panel">
              <MethodTabs value={method} onChange={setMethod} />
              <div className="grid p-5 sm:p-6">
                <MethodPanel isActive={method === "card"}>
                  <CheckoutPanel />
                </MethodPanel>
                <MethodPanel isActive={method === "crypto"}>
                  <CryptoPanel />
                </MethodPanel>
              </div>
            </div>
          )}
        </div>
      </div>
    </div>
  );
}
