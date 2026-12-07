"use client";

import { HugeiconsIcon } from "@hugeicons/react";
import {
  InformationCircleIcon,
  Loading03Icon,
  SquareLock02Icon,
} from "@hugeicons/core-free-icons";
import { useEffect, useRef, useState } from "react";
import {
  cardSupport,
  maxAmount,
  plans,
  presetAmounts,
  type Plan,
} from "../../data/support";
import { cn } from "../../lib/cn";
import { PolarLogo, SupportIcon } from "../ui/icon";
import { choiceStyle, focusRing } from "./choice";

// Preselected so the big price never opens empty.
const defaultAmount = 25;

async function createCheckout(plan: Plan, amount: number): Promise<string> {
  const res = await fetch("/api/checkout", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ plan, amount }),
  });
  const body = (await res.json().catch(() => null)) as {
    url?: string;
    error?: string;
  } | null;
  if (!res.ok || !body?.url) {
    throw new Error(body?.error ?? "The checkout could not be opened.");
  }
  return body.url;
}

export function CheckoutPanel() {
  const [plan, setPlan] = useState<Plan>("one-time");
  const [preset, setPreset] = useState<number | null>(defaultAmount);
  // The chip to fall back to when "Other" is left empty, so a price is never blank.
  const lastPreset = useRef(defaultAmount);
  const [custom, setCustom] = useState("");
  const [pending, setPending] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const amount = preset ?? Number(custom);
  const valid = Number.isInteger(amount) && amount >= 1 && amount <= maxAmount;
  const cadence = plan === "monthly" ? " / month" : "";
  const action = plan === "monthly" ? "Subscribe for" : "Buy for";

  // Back from Polar restores this page from the back-forward cache, spinner and all.
  useEffect(() => {
    const reset = (event: PageTransitionEvent) => {
      if (event.persisted) setPending(false);
    };
    window.addEventListener("pageshow", reset);
    return () => window.removeEventListener("pageshow", reset);
  }, []);

  async function open() {
    if (!valid || pending) return;
    setPending(true);
    setError(null);
    try {
      // Polar's own page, so the address bar shows who takes the payment.
      window.location.assign(await createCheckout(plan, amount));
    } catch (cause) {
      setPending(false);
      setError(
        cause instanceof Error
          ? cause.message
          : "The checkout could not be opened.",
      );
    }
  }

  return (
    <>
      <div className="flex items-center justify-between gap-4">
        <p className="font-mono text-eyebrow uppercase text-fg-muted">
          {cardSupport.label}
        </p>
        <fieldset className="flex gap-1">
          <legend className="sr-only">Frequency</legend>
          {plans.map((option) => (
            <label
              key={option.id}
              className={cn(
                "cursor-pointer rounded-md px-2 py-1 text-small font-medium transition-colors",
                focusRing,
                plan === option.id ? "text-fg" : "text-fg-muted hover:text-fg",
              )}
            >
              <input
                type="radio"
                name="plan"
                value={option.id}
                checked={plan === option.id}
                onChange={() => setPlan(option.id)}
                className="sr-only"
              />
              {option.label}
            </label>
          ))}
        </fieldset>
      </div>

      <p className="mt-3 font-rounded text-display text-fg">
        ${valid ? amount : 0}
        <span className="ml-1.5 text-subheading font-medium text-fg-subtle">
          USD{cadence}
        </span>
      </p>

      <fieldset className="mt-4">
        <legend className="sr-only">Price in US dollars{cadence}</legend>
        <div className="flex flex-wrap gap-2">
          {presetAmounts.map((value) => (
            <button
              key={value}
              type="button"
              aria-pressed={preset === value}
              onClick={() => {
                setPreset(value);
                setCustom("");
              }}
              className={cn(
                "h-8 rounded-full px-3.5 font-mono text-small",
                choiceStyle(preset === value),
              )}
            >
              ${value}
            </button>
          ))}
          <label
            className={cn(
              "flex h-8 w-24 cursor-text items-center gap-0.5 rounded-full px-3.5 font-mono text-small",
              choiceStyle(preset === null),
            )}
          >
            <span className={custom === "" ? "sr-only" : "text-fg-subtle"}>
              $
            </span>
            <input
              inputMode="numeric"
              placeholder="Other"
              aria-label={`Other price in US dollars${cadence}`}
              value={custom}
              onFocus={() => {
                if (preset !== null) lastPreset.current = preset;
                setPreset(null);
              }}
              onBlur={() => {
                if (custom === "") setPreset(lastPreset.current);
              }}
              onChange={(event) => {
                setPreset(null);
                setCustom(event.target.value.replace(/\D/g, "").slice(0, 5));
              }}
              className="w-full bg-transparent text-fg outline-none placeholder:font-sans placeholder:text-fg-muted"
            />
          </label>
        </div>

        <ul className="mt-5 space-y-1 rounded-xl bg-well px-4 py-3 text-small">
          {cardSupport.perks.map((perk) => (
            <li key={perk} className="flex justify-between gap-4">
              <span className="text-fg-muted">{perk}</span>
              <span className="text-fg">{cardSupport.included}</span>
            </li>
          ))}
        </ul>

        <button
          type="button"
          onClick={open}
          disabled={!valid || pending}
          className="mt-4 inline-flex h-11 w-full items-center justify-center gap-2 rounded-xl bg-violet text-small font-medium text-white transition-colors hover:bg-violet-deep active:translate-y-px disabled:cursor-not-allowed disabled:opacity-50"
        >
          {pending ? (
            <HugeiconsIcon
              icon={Loading03Icon}
              size={16}
              className="animate-spin"
            />
          ) : (
            <SupportIcon size={16} />
          )}
          {valid ? `${action} $${amount}${cadence}` : "Choose a price"}
        </button>
        <p className="mt-3 flex gap-2 text-caption text-fg-muted">
          <HugeiconsIcon
            icon={InformationCircleIcon}
            size={14}
            className="mt-0.5 shrink-0 text-fg-subtle"
            aria-hidden="true"
          />
          {plan === "monthly"
            ? "Renews monthly until you cancel."
            : "A one-time purchase that doesn't renew."}
        </p>
        <p
          role="status"
          className={cn("text-small text-fg", error ? "mt-3" : "sr-only")}
        >
          {error}
        </p>
      </fieldset>

      <div className="mt-auto pt-5">
        <p className="flex gap-2.5 border-t border-border pt-4 text-small text-fg-muted">
          <HugeiconsIcon
            icon={SquareLock02Icon}
            size={16}
            className="mt-1 shrink-0"
            aria-hidden="true"
          />
          <span>
            Payments secured by{" "}
            <a
              href="https://polar.sh"
              target="_blank"
              rel="noreferrer"
              className="text-fg transition-opacity hover:opacity-80"
            >
              <PolarLogo height={14} className="inline-block align-[-2px]" />
            </a>
            .
          </span>
        </p>
      </div>
    </>
  );
}
