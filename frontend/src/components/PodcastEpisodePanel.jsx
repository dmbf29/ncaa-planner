import { useCallback, useEffect, useRef, useState } from "react";
import { Link } from "react-router-dom";
import { clsx } from "clsx";
import Card from "./Card";
import {
  fetchPodcastEpisode,
  fetchPodcastFileUrl,
  fetchPodcastReadiness,
  fetchPodcastScript,
  fetchPodcastSources,
  savePodcastScript,
  setPodcastFactCheckFix,
  startPodcastStep,
  stopPodcastStep,
} from "../lib/apiClient";
import { weeklySlug } from "../lib/podcastWeeks";

const POLL_MS = 3000;

const buttonPrimary =
  "rounded-md bg-burnt px-4 py-2 text-sm font-semibold text-white shadow-card transition hover:-translate-y-0.5 disabled:cursor-not-allowed disabled:opacity-60 disabled:hover:translate-y-0";
const buttonSecondary =
  "rounded-md border border-border px-4 py-2 text-sm text-charcoal transition hover:bg-border/30 disabled:cursor-not-allowed disabled:opacity-60 dark:border-darkborder dark:text-white dark:hover:bg-white/10";

const SHOWS = {
  weekly: {
    title: "Weekly Episode",
    blurb:
      "One episode of Rising in the Sun Belt: a recap of the week you pick, then a preview of the next week's games with the hosts' bets.",
  },
  win_totals: {
    title: "Win Totals: Over/Under",
    blurb:
      "Projected Vegas-style win totals for our coached teams, with each full schedule read game by game, the coin-flip games debated, a Hot Seat Check on every head coach, and a conference champion prediction.",
  },
  roster_breakdown: {
    title: "Roster Breakdown",
    blurb:
      "Where each team stands, then a position-by-position comparison of our starting rooms against each other, the conference and last year, closing with the hosts' roster verdicts.",
  },
  midseason_report_cards: {
    title: "Midseason Report Cards",
    blurb:
      "Letter-grade debate for our coached teams: record, pace against the preseason Vegas number, signature wins and bad losses, team stats and conference standing, ending with what it'll take to improve.",
  },
  cfp_rankings_reveal: {
    title: "CFP Rankings Reveal",
    blurb:
      "A reaction show to one release of the College Football Playoff rankings: the countdown, the bracket if the season ended today, risers and fallers, the committee chair's explanations on ESPN, bubble watch, our teams, and what the week ahead could change. The release after the conference championships is the final field.",
  },
  end_of_season_report_cards: {
    title: "End of Season Report Cards",
    blurb:
      "Final letter-grade debate for our coached teams, ending with season awards and each conference's actual champion against our preseason prediction. Run after the bowl games, before the transfer portal.",
  },
  portal_preview: {
    title: "Portal Preview",
    blurb:
      "Roster-planning preview ahead of the transfer portal: graduating seniors, early draft declarations, the most important losses, and which position groups need a new starter or more depth.",
  },
  nsd_breakdown: {
    title: "Signing Day Breakdown",
    blurb:
      "How our coached teams recruited: each class's size, stars and national rank, a position-by-position scorecard of starters lost versus players signed, the splash signing and the biggest hole left open.",
  },
};

const PIPELINE_BLURB =
  "One button writes the script from your data, fact-checks it, makes the cover, then voices and mixes the episode. You can read the fact-check report and listen before you publish it to the podcast feed.";

function StepRow({ state, label, detail }) {
  const icon = { done: "✓", running: "…", failed: "✕", pending: "○" }[state];
  return (
    <li className="flex items-start gap-3">
      <span
        className={clsx(
          "mt-0.5 flex h-5 w-5 shrink-0 items-center justify-center rounded-full text-xs font-bold",
          state === "done" && "bg-success text-white",
          state === "running" && "animate-pulse bg-burnt text-white",
          state === "failed" && "bg-danger text-white",
          state === "pending" && "border border-border text-textSecondary dark:border-darkborder",
        )}
        aria-hidden="true"
      >
        {icon}
      </span>
      <div className="min-w-0">
        <p className={clsx("text-sm", state === "pending" ? "text-textSecondary" : "text-charcoal dark:text-white")}>
          {label}
        </p>
        {detail && <p className="text-xs text-textSecondary">{detail}</p>}
      </div>
    </li>
  );
}

function Collapsible({ title, children, onOpen }) {
  return (
    <details
      className="rounded-md border border-border dark:border-darkborder"
      onToggle={(event) => event.currentTarget.open && onOpen?.()}
    >
      <summary className="cursor-pointer px-3 py-2 text-sm font-semibold text-charcoal dark:text-white">{title}</summary>
      <div className="border-t border-border p-3 dark:border-darkborder">{children}</div>
    </details>
  );
}

const FACT_CHECK_KINDS = {
  fixed: { label: "Fixed", className: "bg-success/15 text-success" },
  needs_review: { label: "Your call", className: "bg-warning/15 text-warning" },
  rejected: { label: "Second reviewer disagreed", className: "bg-warmgray/20 text-textSecondary" },
};

// Every fact-check flag with the line as written and the fix, and a button to swap between them in the script.
// Swapping changes the script, so the audio has to be made again before publishing.
function FactCheckList({ issues, locked, onToggle }) {
  const [pending, setPending] = useState(null);
  const [error, setError] = useState(null);

  const toggle = async (index, applied) => {
    setPending(index);
    setError(null);
    try {
      await onToggle(index, applied);
    } catch (err) {
      setError(err.message);
    } finally {
      setPending(null);
    }
  };

  return (
    <div className="space-y-3">
      {error && <p className="text-sm text-danger">{error}</p>}
      {issues.map((issue, index) => {
        const kind = FACT_CHECK_KINDS[issue.kind] || FACT_CHECK_KINDS.rejected;
        return (
          <div key={`${issue.turn}-${index}`} className="space-y-2 rounded-md border border-border p-3 text-sm dark:border-darkborder">
            <div className="flex flex-wrap items-center gap-2">
              <span className={clsx("rounded px-2 py-0.5 text-xs font-semibold", kind.className)}>{kind.label}</span>
              <span className="text-xs text-textSecondary">
                Line {issue.turn} ({issue.speaker}){issue.applied ? " · fix is in the script" : " · original line is in the script"}
              </span>
            </div>
            <p className="text-charcoal dark:text-white">{issue.problem}</p>
            <p className={clsx("text-xs", issue.applied ? "text-textSecondary line-through" : "text-charcoal dark:text-white")}>
              <span className="font-semibold not-italic">Said:</span> {issue.said}
            </p>
            {issue.fix && (
              <p className={clsx("text-xs", issue.applied ? "text-charcoal dark:text-white" : "text-textSecondary")}>
                <span className="font-semibold">Fix:</span> {issue.fix === "CUT" ? "Cut this line from the script" : issue.fix}
              </p>
            )}
            <p className="text-xs text-textSecondary">
              <span className="font-semibold">Source:</span> {issue.source}
            </p>
            {issue.reason && (
              <p className="text-xs text-textSecondary">
                <span className="font-semibold">Why it was left alone:</span> {issue.reason}
              </p>
            )}
            {issue.fix && (
              <button
                type="button"
                disabled={locked || pending !== null}
                onClick={() => toggle(index, !issue.applied)}
                className={buttonSecondary}
              >
                {pending === index ? "Saving..." : issue.applied ? "Undo: put the original line back" : "Use this fix"}
              </button>
            )}
          </div>
        );
      })}
    </div>
  );
}

function ScriptEditor({ dynastyId, seasonId, slug, locked, onSaved }) {
  const [text, setText] = useState(null);
  const [saved, setSaved] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState(null);
  const [expanded, setExpanded] = useState(false);

  useEffect(() => {
    if (!expanded) return undefined;
    const onKey = (event) => event.key === "Escape" && setExpanded(false);
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, [expanded]);

  const load = useCallback(async () => {
    if (text !== null) return;
    try {
      const script = await fetchPodcastScript(dynastyId, seasonId, slug);
      setText(script || "");
      setSaved(script || "");
    } catch (err) {
      setError(err.message);
    }
  }, [dynastyId, seasonId, slug, text]);

  const save = async () => {
    setBusy(true);
    setError(null);
    try {
      await savePodcastScript(dynastyId, seasonId, slug, text);
      setSaved(text);
      onSaved();
    } catch (err) {
      setError(err.message);
    } finally {
      setBusy(false);
    }
  };

  return (
    <Collapsible title="Script (editable)" onOpen={load}>
      {text === null ? (
        <p className="text-sm text-textSecondary">{error || "Loading the script..."}</p>
      ) : (
        <div
          className={clsx(
            "space-y-2",
            expanded && "fixed inset-0 z-50 flex flex-col space-y-3 bg-white p-6 dark:bg-charcoal",
          )}
        >
          <div className="flex items-start justify-between gap-3">
            <p className="text-xs text-textSecondary">
              One line per turn, each starting with &ldquo;ARLIS: &rdquo; or &ldquo;TY: &rdquo;. Editing after the
              voices are made means producing the audio again.
            </p>
            <button type="button" onClick={() => setExpanded(!expanded)} className={clsx(buttonSecondary, "shrink-0")}>
              {expanded ? "Close (Esc)" : "Expand"}
            </button>
          </div>
          <textarea
            value={text}
            onChange={(event) => setText(event.target.value)}
            disabled={locked}
            rows={expanded ? undefined : 16}
            className={clsx(
              "w-full rounded-md border border-border bg-transparent p-2 font-mono text-charcoal dark:border-darkborder dark:text-white",
              expanded ? "mx-auto min-h-0 max-w-4xl flex-1 text-base leading-relaxed" : "resize-y text-xs",
            )}
          />
          <div className="flex items-center gap-3">
            <button type="button" onClick={save} disabled={busy || locked || text === saved} className={buttonSecondary}>
              {busy ? "Saving..." : "Save script"}
            </button>
            {text !== saved && <span className="text-xs text-warning">Unsaved changes</span>}
            {error && <span className="text-xs text-danger">{error}</span>}
          </div>
        </div>
      )}
    </Collapsible>
  );
}

// The markdown the script is written and fact-checked from, read-only, with copy and download for each document.
function SourceDocuments({ dynastyId, seasonId, slug, filePrefix }) {
  const [sources, setSources] = useState(null);
  const [active, setActive] = useState(0);
  const [error, setError] = useState(null);
  const [copied, setCopied] = useState(false);

  const load = useCallback(async () => {
    if (sources !== null) return;
    try {
      setSources(await fetchPodcastSources(dynastyId, seasonId, slug));
    } catch (err) {
      setError(err.message);
    }
  }, [dynastyId, seasonId, slug, sources]);

  const doc = sources?.[active];

  const copy = async () => {
    await navigator.clipboard.writeText(doc.markdown);
    setCopied(true);
    setTimeout(() => setCopied(false), 1500);
  };

  const download = () => {
    const url = URL.createObjectURL(new Blob([doc.markdown], { type: "text/markdown" }));
    const link = document.createElement("a");
    link.href = url;
    link.download = `${filePrefix}_${doc.file}`;
    link.click();
    URL.revokeObjectURL(url);
  };

  return (
    <Collapsible title="Source documents (markdown)" onOpen={load}>
      {sources === null ? (
        <p className="text-sm text-textSecondary">{error || "Loading..."}</p>
      ) : sources.length === 0 ? (
        <p className="text-sm text-textSecondary">No source documents yet.</p>
      ) : (
        <div className="space-y-2">
          <div className="flex flex-wrap items-center gap-2">
            {sources.map((source, index) => (
              <button
                key={source.file}
                type="button"
                onClick={() => setActive(index)}
                className={clsx(
                  "rounded-md border px-2.5 py-1 text-xs transition",
                  index === active
                    ? "border-burnt bg-burnt text-white"
                    : "border-border text-charcoal hover:bg-border/30 dark:border-darkborder dark:text-white dark:hover:bg-white/10",
                )}
              >
                {source.label}
              </button>
            ))}
            <span className="flex-1" />
            <button type="button" onClick={copy} className={clsx(buttonSecondary, "px-2.5 py-1 text-xs")}>
              {copied ? "Copied!" : "Copy"}
            </button>
            <button type="button" onClick={download} className={clsx(buttonSecondary, "px-2.5 py-1 text-xs")}>
              Download .md
            </button>
          </div>
          <pre className="max-h-[32rem] overflow-auto whitespace-pre-wrap rounded-md bg-charcoal/5 p-3 font-mono text-xs text-charcoal dark:bg-white/5 dark:text-white">
            {doc.markdown}
          </pre>
        </div>
      )}
    </Collapsible>
  );
}

// The weekly episode's Game Preview cards: a portrait TV scouting graphic of every game it previews, for the group
// chat. Drawing them is free (no API calls); publishing draws them on its own when they're missing and attaches them
// to the Discord announcement, and "Send to Discord" puts re-drawn cards on that same message.
function GamePreviews({ dynastyId, seasonId, slug, previews, published, job, busy, version, onStart }) {
  const [urls, setUrls] = useState({});
  const [shareError, setShareError] = useState(null);
  const cards = previews.cards || [];
  const cardKey = `${previews.madeAt}-${version}`;
  const drawing = job.state === "running" && job.name === "game_previews";
  const sharing = job.state === "running" && job.name === "share_game_previews";

  useEffect(() => {
    if (!cards.length) {
      setUrls({});
      return undefined;
    }
    let cancelled = false;
    const created = [];
    Promise.all(
      cards.map((card) =>
        fetchPodcastFileUrl(dynastyId, seasonId, slug, `game_previews/${card.gameId}`)
          .then((url) => {
            if (cancelled) URL.revokeObjectURL(url);
            else created.push(url);
            return [card.gameId, url];
          })
          .catch(() => [card.gameId, null]),
      ),
    ).then((entries) => {
      if (!cancelled) setUrls(Object.fromEntries(entries));
    });
    return () => {
      cancelled = true;
      created.forEach((url) => URL.revokeObjectURL(url));
    };
    // cardKey changes whenever the cards are drawn again.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [dynastyId, seasonId, slug, cardKey]);

  const fileName = (card) => `${slug}_${card.title.toLowerCase().replace(/[^a-z0-9]+/g, "-")}.png`;

  const download = (card) => {
    const link = document.createElement("a");
    link.href = urls[card.gameId];
    link.download = fileName(card);
    link.click();
  };

  // On a phone, hands every card to the share sheet (Messages, WhatsApp, ...) in one go.
  const canShareFiles = typeof navigator !== "undefined" && typeof navigator.canShare === "function";
  const share = async () => {
    setShareError(null);
    try {
      const files = await Promise.all(
        cards.map(async (card) => new File([await (await fetch(urls[card.gameId])).blob()], fileName(card), { type: "image/png" })),
      );
      if (!navigator.canShare({ files })) throw new Error("This browser can't share images.");
      await navigator.share({ files, title: "Game previews" });
    } catch (err) {
      if (err.name !== "AbortError") setShareError(err.message);
    }
  };

  const discordNote = !previews.discordConfigured
    ? "Discord isn't set up (DISCORD_WEBHOOK_URL), so these are for downloading only."
    : previews.onDiscord
      ? previews.announcementPosted
        ? "On Discord, attached to the episode announcement. Sending again swaps in the cards as they are now."
        : "On Discord in their own message. Sending again swaps in the cards as they are now."
      : published
        ? previews.announcementPosted
          ? "Not on Discord yet: sending attaches them to the episode announcement."
          : "Not on Discord yet: sending posts them in a message of their own."
        : "Publishing attaches them to the Discord announcement (and draws them first if you haven't).";

  return (
    <div className="space-y-3 border-t border-border pt-5 dark:border-darkborder">
      <div className="flex flex-wrap items-start justify-between gap-3">
        <div>
          <h4 className="font-varsity text-base uppercase tracking-[0.06em] text-charcoal dark:text-white">Game previews</h4>
          <p className="mt-1 max-w-2xl text-xs text-textSecondary">
            A phone-sized scouting card for each game this episode previews: the line, how each offense plays, the tale of the tape
            with national ranks, players to watch with their in-game ratings, best win and worst loss, and the injury report. Made from your data, no API
            credits. {discordNote}
          </p>
        </div>
        <div className="flex flex-wrap gap-2">
          <button type="button" disabled={busy} onClick={() => onStart("game_previews")} className={cards.length ? buttonSecondary : buttonPrimary}>
            {drawing ? "Drawing..." : cards.length ? "Draw again" : "Make game previews"}
          </button>
          {cards.length > 0 && previews.discordConfigured && (
            <button type="button" disabled={busy} onClick={() => onStart("share_game_previews")} className={buttonPrimary}>
              {sharing ? "Sending..." : previews.onDiscord ? "Update on Discord" : "Send to Discord"}
            </button>
          )}
          {cards.length > 0 && canShareFiles && (
            <button type="button" disabled={busy || !cards.every((card) => urls[card.gameId])} onClick={share} className={buttonSecondary}>
              Share...
            </button>
          )}
        </div>
      </div>
      {drawing && job.message && <p className="text-xs text-textSecondary">{job.message}</p>}
      {shareError && <p className="text-sm text-danger">{shareError}</p>}
      {cards.length > 0 && (
        <div className="grid grid-cols-2 gap-3 sm:grid-cols-3 lg:grid-cols-4">
          {cards.map((card) => (
            <figure key={card.gameId} className="space-y-1.5">
              <a
                href={urls[card.gameId] || undefined}
                target="_blank"
                rel="noreferrer"
                className="block aspect-[1080/2340] overflow-hidden rounded-lg border border-border bg-charcoal/5 dark:border-darkborder dark:bg-white/5"
              >
                {urls[card.gameId] ? (
                  <img src={urls[card.gameId]} alt={`Game preview: ${card.title}`} className="h-full w-full object-cover object-top" />
                ) : (
                  <span className="flex h-full items-center justify-center text-xs text-textSecondary">Loading...</span>
                )}
              </a>
              <figcaption className="flex items-center justify-between gap-2 text-xs text-textSecondary">
                <span className="truncate">{card.title}</span>
                <button
                  type="button"
                  disabled={!urls[card.gameId]}
                  onClick={() => download(card)}
                  className="shrink-0 font-semibold text-burnt hover:underline disabled:opacity-50"
                >
                  Download
                </button>
              </figcaption>
            </figure>
          ))}
        </div>
      )}
    </div>
  );
}

function AudioPlayer({ dynastyId, seasonId, slug, version }) {
  const [url, setUrl] = useState(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState(null);

  useEffect(() => () => url && URL.revokeObjectURL(url), [url]);
  useEffect(() => setUrl(null), [version]);

  const load = async () => {
    setBusy(true);
    setError(null);
    try {
      setUrl(await fetchPodcastFileUrl(dynastyId, seasonId, slug, "audio"));
    } catch (err) {
      setError(err.message);
    } finally {
      setBusy(false);
    }
  };

  if (url) return <audio controls src={url} className="w-full" />;
  return (
    <div className="flex items-center gap-3">
      <button type="button" onClick={load} disabled={busy} className={buttonSecondary}>
        {busy ? "Loading audio..." : "Load audio to listen"}
      </button>
      {error && <span className="text-xs text-danger">{error}</span>}
    </div>
  );
}

const READINESS_ICONS = {
  done: { icon: "✓", className: "bg-success text-white" },
  partial: { icon: "½", className: "bg-warning text-white" },
  check: { icon: "?", className: "border border-warning text-warning" },
  missing: { icon: "✕", className: "bg-danger text-white" },
};

// "Before you record": when in the dynasty calendar this show is made, and whether each piece of data it reads is in,
// with a link to where it's uploaded. Optional items (and "check" reminders) never block; they just make a thinner show.
function ReadinessChecklist({ dynastyId, seasonId, slug, refreshKey, defaultOpen }) {
  const [readiness, setReadiness] = useState(null);
  const [error, setError] = useState(null);
  const [checking, setChecking] = useState(false);

  const load = useCallback(async () => {
    setChecking(true);
    try {
      setReadiness(await fetchPodcastReadiness(dynastyId, seasonId, slug));
      setError(null);
    } catch (err) {
      setError(err.message);
    } finally {
      setChecking(false);
    }
  }, [dynastyId, seasonId, slug]);

  useEffect(() => {
    setReadiness(null);
    load();
  }, [load, refreshKey]);

  if (error) return <p className="text-sm text-danger">Couldn&rsquo;t check the data: {error}</p>;
  if (!readiness) return <p className="text-sm text-textSecondary">Checking the data this show needs...</p>;

  const required = readiness.items.filter((item) => item.required);
  const missingRequired = required.filter((item) => item.status !== "done").length;
  const optionalGaps = readiness.items.filter((item) => !item.required && item.status !== "done").length;
  const summary = readiness.ready
    ? optionalGaps
      ? `Ready to record · ${optionalGaps} optional ${optionalGaps === 1 ? "item" : "items"} to look at`
      : "Ready to record"
    : `Not ready · ${missingRequired} of ${required.length} required ${required.length === 1 ? "item" : "items"} missing`;

  return (
    <details
      open={defaultOpen || !readiness.ready}
      className={clsx(
        "rounded-md border",
        readiness.ready ? "border-success/40 bg-success/5" : "border-warning/50 bg-warning/5",
      )}
    >
      <summary className="flex cursor-pointer flex-wrap items-center gap-2 px-3 py-2 text-sm">
        <span className="font-semibold text-charcoal dark:text-white">Before you record</span>
        <span className={clsx("text-xs font-semibold", readiness.ready ? "text-success" : "text-warning")}>{summary}</span>
      </summary>
      <div className="space-y-3 border-t border-border/60 px-3 py-3 dark:border-darkborder">
        {readiness.timing && (
          <p className="text-xs text-textSecondary">
            <span className="font-semibold uppercase tracking-wide">When:</span> {readiness.timing}
          </p>
        )}
        <ul className="space-y-2">
          {readiness.items.map((item) => {
            const icon = READINESS_ICONS[item.status] || READINESS_ICONS.missing;
            return (
              <li key={item.label} className="flex items-start gap-3">
                <span
                  className={clsx("mt-0.5 flex h-5 w-5 shrink-0 items-center justify-center rounded-full text-xs font-bold", icon.className)}
                  aria-label={item.status}
                >
                  {icon.icon}
                </span>
                <div className="min-w-0 flex-1">
                  <p className="text-sm text-charcoal dark:text-white">
                    {item.label}
                    {!item.required && <span className="ml-2 text-xs text-textSecondary">optional</span>}
                    {item.link && item.status !== "done" && (
                      <Link to={item.link} className="ml-2 text-xs font-semibold text-burnt hover:underline">
                        {item.linkLabel || "Go upload"} →
                      </Link>
                    )}
                  </p>
                  {item.detail && <p className="text-xs text-textSecondary">{item.detail}</p>}
                </div>
              </li>
            );
          })}
        </ul>
        <button type="button" onClick={load} disabled={checking} className={clsx(buttonSecondary, "px-2.5 py-1 text-xs")}>
          {checking ? "Checking..." : "Check again"}
        </button>
      </div>
    </details>
  );
}

// The CFP rankings start in Week 10; the last release (the final rankings) is the poll entering the first bowl week.
const CFP_FIRST_WEEK = 10;
const CFP_LAST_WEEK = 16;

function PodcastEpisodePanel({ season, weeks, kind = "weekly" }) {
  const weekly = kind === "weekly";
  const cfp = kind === "cfp_rankings_reveal";
  const pickWeek = weekly || cfp;
  const [weekNumber, setWeekNumber] = useState(null);
  // CFP releases: the weeks whose rankings changed (the server refuses the others).
  const [cfpWeeks, setCfpWeeks] = useState(null);
  const [episode, setEpisode] = useState(null);
  const [loadError, setLoadError] = useState(null);
  const [actionError, setActionError] = useState(null);
  const [starting, setStarting] = useState(false);
  const [stopping, setStopping] = useState(false);
  const [artUrl, setArtUrl] = useState(null);
  const [mediaVersion, setMediaVersion] = useState(0);
  const [episodeNumber, setEpisodeNumber] = useState("");
  // What the editor should know that the data doesn't say; null until typed, so a saved note isn't overwritten.
  const [notes, setNotes] = useState(null);
  const [scriptVersion, setScriptVersion] = useState(0);
  const wasRunning = useRef(false);

  const dynastyId = season.dynastyId;
  const seasonId = season.id;
  // The weekly episode and the CFP show are picked by week; the other season-long shows have one episode a season.
  const slug = weekly
    ? weekNumber === null ? null : weeklySlug(weekNumber)
    : cfp
      ? weekNumber === null ? null : `cfp-week-${weekNumber}`
      : kind;
  const copy = SHOWS[kind];

  const load = useCallback(async () => {
    if (slug === null) return null;
    try {
      const data = await fetchPodcastEpisode(dynastyId, seasonId, slug);
      setEpisode(data);
      setLoadError(null);
      return data;
    } catch (err) {
      setLoadError(err.message);
      return null;
    }
  }, [dynastyId, seasonId, slug]);

  // On arrival, pre-select the week after the last published episode (the first week if none are).
  useEffect(() => {
    if (!weekly || !weeks.length) return undefined;
    let cancelled = false;
    Promise.all(
      weeks.map((week) =>
        fetchPodcastEpisode(dynastyId, seasonId, weeklySlug(week.number))
          .then((data) => Boolean(data?.steps?.published))
          .catch(() => true),
      ),
    ).then((published) => {
      if (cancelled) return;
      const next = Math.min(published.lastIndexOf(true) + 1, weeks.length - 1);
      setWeekNumber((current) => current ?? weeks[next].number);
    });
    return () => {
      cancelled = true;
    };
  }, [weekly, weeks, dynastyId, seasonId]);

  // The CFP show lists only the weeks with a new release, and starts on the latest one.
  useEffect(() => {
    if (!cfp || !weeks.length) return undefined;
    let cancelled = false;
    const candidates = weeks.filter((week) => week.number >= CFP_FIRST_WEEK && week.number <= CFP_LAST_WEEK);
    Promise.all(
      candidates.map((week) =>
        fetchPodcastEpisode(dynastyId, seasonId, `cfp-week-${week.number}`)
          .then((data) => data.recapLabel || week.label)
          .catch(() => null),
      ),
    ).then((labels) => {
      if (cancelled) return;
      // The server names each release by the weeks it stayed current ("Week 14 & Conference Championship").
      const releases = candidates
        .map((week, index) => ({ ...week, label: labels[index] }))
        .filter((week) => week.label !== null);
      setCfpWeeks(releases);
      setWeekNumber((current) => current ?? releases[releases.length - 1]?.number ?? null);
    });
    return () => {
      cancelled = true;
    };
  }, [cfp, weeks, dynastyId, seasonId]);

  // Picking a week resets everything, then loads that week's state.
  useEffect(() => {
    setEpisode(null);
    setActionError(null);
    setEpisodeNumber("");
    setNotes(null);
    wasRunning.current = false;
    load();
  }, [load]);

  const running = episode?.job?.state === "running";

  // Poll while a step runs in the background; when it ends, reload the media it may have changed.
  useEffect(() => {
    if (!running) {
      if (wasRunning.current) {
        setMediaVersion((v) => v + 1);
        setScriptVersion((v) => v + 1);
      }
      wasRunning.current = false;
      return undefined;
    }
    wasRunning.current = true;
    const timer = setInterval(load, POLL_MS);
    return () => clearInterval(timer);
  }, [running, load]);

  const hasArt = episode?.steps?.art;
  useEffect(() => {
    if (!hasArt || slug === null) {
      setArtUrl(null);
      return undefined;
    }
    let cancelled = false;
    let created = null;
    fetchPodcastFileUrl(dynastyId, seasonId, slug, "art")
      .then((url) => {
        created = url;
        if (cancelled) URL.revokeObjectURL(url);
        else setArtUrl(url);
      })
      .catch(() => !cancelled && setArtUrl(null));
    return () => {
      cancelled = true;
      if (created) URL.revokeObjectURL(created);
    };
  }, [hasArt, slug, dynastyId, seasonId, mediaVersion]);

  // Swaps a fact-check fix in or out of the script, then reloads the script editor so it can't save over the change.
  const toggleFix = async (index, applied) => {
    setEpisode(await setPodcastFactCheckFix(dynastyId, seasonId, slug, index, applied));
    setScriptVersion((version) => version + 1);
  };

  const start = async (step, body = {}) => {
    setStarting(true);
    setActionError(null);
    try {
      setEpisode(await startPodcastStep(dynastyId, seasonId, slug, step, body));
    } catch (err) {
      setActionError(err.message);
    } finally {
      setStarting(false);
    }
  };

  const stop = async () => {
    if (!window.confirm("Stop this step?\n\nFinished work is kept, so running it again picks up where it left off. Anything it was in the middle of is done over.")) return;
    setStopping(true);
    setActionError(null);
    try {
      setEpisode(await stopPodcastStep(dynastyId, seasonId, slug));
    } catch (err) {
      setActionError(err.message);
      load(); // it may have just finished on its own
    } finally {
      setStopping(false);
    }
  };

  const steps = episode?.steps || {};
  const job = episode?.job || {};
  const failed = ["failed", "interrupted", "stopped"].includes(job.state);
  const busy = starting || running;
  const prepared = steps.factCheck;
  const edit = episode?.edit;
  const noteText = notes ?? edit?.notes ?? "";
  const withNotes = notes === null ? {} : { notes };
  // The script is written but the last read hasn't happened (it failed, or the episode predates it).
  const needsEdit = prepared && edit?.enabled && !steps.edit && (!steps.audio || episode.audioStale);

  const undoEdit = async () => {
    await start("undo_edit");
    setScriptVersion((version) => version + 1);
  };

  const notesField = edit?.enabled && (
    <label className="block space-y-1">
      <span className="text-xs font-semibold text-charcoal dark:text-white">Notes for the editor (optional)</span>
      <textarea
        value={noteText}
        onChange={(event) => setNotes(event.target.value)}
        disabled={busy}
        rows={3}
        placeholder="Things only you saw, like how a game really ended: &ldquo;Ole Miss recovered an onside kick after making it 21-10.&rdquo;"
        className="w-full resize-y rounded-md border border-border bg-transparent p-2 text-xs text-charcoal dark:border-darkborder dark:text-white"
      />
    </label>
  );
  // A published episode whose script was edited afterwards needs its voices made again before it is published over.
  const needsAudio = prepared && (!steps.audio || episode.audioStale);
  // A published episode keeps its number when it is published again.
  const episodeToPublish = steps.published ? episode.published.episode : episodeNumber === "" ? episode?.suggestedEpisode : Number(episodeNumber);

  // keepArt keeps the cover (for when the source data changed but the games and picks on it didn't).
  const startOver = async (keepArt = false) => {
    const live = steps.published ? "\n\nThe published episode stays in the feed until you publish the new one over it." : "";
    const what = keepArt ? "script and audio (the cover stays)" : "script, audio and cover";
    const ok = window.confirm(
      `Throw away this episode's ${what} and start again?\n\nMaking it again uses voice credits and your Claude plan.${live}`,
    );
    if (ok) await start("reset", keepArt ? { keepArt: true } : {});
  };

  const publish = () => {
    const replacing = steps.published ? "\n\nThis episode is already in the feed; publishing replaces its audio and details." : "";
    const ok = window.confirm(
      `Publish "${episode.title}" as Season ${episode.seasonNumber}, Episode ${episodeToPublish}?\n\n` +
        `Spotify and other apps pick it up from the feed on their own.${replacing}`,
    );
    if (ok) start("publish", { episode: episodeToPublish });
  };

  const stepState = (done, runningNames) => {
    if (done) return "done";
    if (running && runningNames.includes(job.name)) return "running";
    if (failed && runningNames.includes(job.name)) return "failed";
    return "pending";
  };

  const activeDetail = (names) => (running && names.includes(job.name) ? job.message : undefined);
  const factCheck = episode?.factCheck;
  const factCheckSummary =
    factCheck && factCheck.fixed !== undefined
      ? `${factCheck.fixed} fixed automatically, ${factCheck.needsReview} need your call, ${factCheck.rejected} flagged but left alone`
      : undefined;

  return (
    <Card>
      <div className="space-y-5 p-5">
        <div>
          <h3 className="font-varsity text-lg uppercase tracking-[0.06em] text-charcoal dark:text-white">{copy.title}</h3>
          <p className="mt-1 text-sm text-textSecondary">
            {copy.blurb} {PIPELINE_BLURB}
          </p>
        </div>

        {cfp && (
          <div className="space-y-1.5">
            <p className="text-xs uppercase tracking-wide text-textSecondary">Rankings release</p>
            <p className="text-xs text-textSecondary/80">
              Sync the rankings from Dynasty Rewired first. Only weeks whose CFP rankings changed are listed; the week&rsquo;s games are
              treated as not played yet.
            </p>
            {cfpWeeks === null && <p className="text-sm text-textSecondary">Loading...</p>}
            {cfpWeeks?.length === 0 && <p className="text-sm text-textSecondary">No CFP rankings have been released yet this season.</p>}
            <div className="flex flex-wrap gap-2 pt-1">
              {(cfpWeeks || []).map((week) => (
                <button
                  key={week.number}
                  type="button"
                  disabled={running}
                  onClick={() => setWeekNumber(week.number)}
                  className={clsx(
                    "rounded-md border px-3 py-1.5 text-sm transition disabled:cursor-not-allowed disabled:opacity-60",
                    weekNumber === week.number
                      ? "border-burnt bg-burnt text-white"
                      : "border-border text-charcoal hover:bg-border/30 dark:border-darkborder dark:text-white dark:hover:bg-white/10",
                  )}
                >
                  {week.label}
                </button>
              ))}
            </div>
          </div>
        )}

        {weekly && (
          <div className="space-y-1.5">
            <p className="text-xs uppercase tracking-wide text-textSecondary">Week to recap</p>
            <p className="text-xs text-textSecondary/80">
              The week after it is previewed. Pick Season Opener for a preview-only episode of the first games, with no recap (when a team plays in Week 0, that is Week 0&rsquo;s games, and Week 0 is the recap of them plus the Week 1 preview). Run this once the game is advanced, the rosters, poll and lines are updated.
            </p>
            <div className="flex flex-wrap gap-2 pt-1">
              {weeks.map((week) => (
                <button
                  key={week.number}
                  type="button"
                  disabled={running}
                  onClick={() => setWeekNumber(week.number)}
                  className={clsx(
                    "rounded-md border px-3 py-1.5 text-sm transition disabled:cursor-not-allowed disabled:opacity-60",
                    weekNumber === week.number
                      ? "border-burnt bg-burnt text-white"
                      : "border-border text-charcoal hover:bg-border/30 dark:border-darkborder dark:text-white dark:hover:bg-white/10",
                  )}
                >
                  {week.label}
                </button>
              ))}
            </div>
          </div>
        )}

        {slug !== null && (
          <ReadinessChecklist
            key={slug}
            dynastyId={dynastyId}
            seasonId={seasonId}
            slug={slug}
            refreshKey={mediaVersion}
            defaultOpen={!episode?.steps?.markdown}
          />
        )}

        {!pickWeek && !episode && !loadError && <p className="text-sm text-textSecondary">Loading...</p>}

        {loadError && <p className="text-sm text-danger">{loadError}</p>}

        {slug !== null && episode && (
          <div className="grid gap-6 border-t border-border pt-5 dark:border-darkborder md:grid-cols-[minmax(0,22rem)_1fr]">
            <div className="space-y-3">
              <div className="aspect-square overflow-hidden rounded-lg border border-border bg-charcoal/5 dark:border-darkborder dark:bg-white/5">
                {artUrl ? (
                  <img src={artUrl} alt={`Cover art for ${episode.title}`} className="h-full w-full object-cover" />
                ) : (
                  <div className="flex h-full items-center justify-center p-6 text-center text-sm text-textSecondary">
                    {running && ["prepare", "make", "regenerate_art"].includes(job.name)
                      ? slug.endsWith("_report_cards")
                        ? "The cover shows the hosts' grades, so it's drawn once the script is done..."
                        : "Artwork is generated early in the run..."
                      : "The cover art shows up here once the episode is prepared."}
                  </div>
                )}
              </div>
              {steps.art && (
                <div className="flex flex-wrap gap-2">
                  {!steps.published && (
                    <button type="button" disabled={busy} onClick={() => start("regenerate_art")} className={buttonSecondary}>
                      Regenerate art
                    </button>
                  )}
                  <button type="button" disabled={busy} onClick={() => startOver(true)} className={buttonSecondary}>
                    Start over, keep cover
                  </button>
                  <button type="button" disabled={busy} onClick={() => startOver(false)} className={buttonSecondary}>
                    Start over
                  </button>
                </div>
              )}
              {weekly && episode.recapOnly && (
                <p className="text-xs text-textSecondary">
                  {episode.scoreboardOnly
                    ? "The games still to play were already previewed in an earlier episode, so this one recaps the week and grades the hosts' bets, with the show cover."
                    : "None of our coached teams plays again, so this is a recap-only episode with the show cover."}
                </p>
              )}
            </div>

            <div className="space-y-4">
              <div>
                <p className="font-semibold text-charcoal dark:text-white">
                  {episode.title}
                </p>
                <p className="text-xs text-textSecondary">
                  Season {episode.seasonNumber} · Episode {steps.published ? episode.published.episode : episodeToPublish}
                </p>
              </div>

              <ul className="space-y-3">
                <StepRow
                  state={stepState(steps.markdown, ["build_sources", "sources", "prepare", "make"])}
                  label={weekly ? `${episode.opener ? "" : "Recap and "} ${episode.previewLabel || `Week ${episode.previewWeek}`} preview from your data` : "Source document from your data"}
                  detail={activeDetail(["sources", "prepare", "make"])}
                />
                <StepRow state={steps.art ? "done" : stepState(false, ["prepare", "make", "regenerate_art"])} label="Cover art" />
                <StepRow
                  state={steps.script ? "done" : stepState(false, ["prepare", "make"])}
                  label="Script"
                  detail={episode.scriptWords ? `${episode.scriptWords.toLocaleString()} words, about ${Math.round(episode.scriptWords / 189)} min` : undefined}
                />
                <StepRow state={stepState(steps.factCheck, ["prepare", "make"])} label="Fact-check" detail={factCheckSummary} />
                {edit?.enabled && (
                  <StepRow
                    state={stepState(steps.edit, ["edit", "prepare", "make"])}
                    label="Claude Code edit"
                    detail={activeDetail(["edit"])}
                  />
                )}
                <StepRow
                  state={stepState(steps.audio ? !episode.audioStale : steps.published, ["produce", "make"])}
                  label="Voices and music mix"
                  detail={activeDetail(["produce", "make"]) || (episode.audioStale ? "The script changed since the voices were made" : undefined)}
                />
                <StepRow
                  state={stepState(steps.published, ["publish"])}
                  label="Published to the podcast feed"
                  detail={activeDetail(["publish"])}
                />
              </ul>

              {running && job.stoppable && (
                <button type="button" onClick={stop} disabled={stopping} className={buttonSecondary}>
                  {stopping ? "Stopping..." : "Stop"}
                </button>
              )}

              {job.state === "stopped" && (
                <p className="rounded-md border border-border p-3 text-sm text-textSecondary dark:border-darkborder">
                  You stopped the {job.name?.replaceAll("_", " ")} step. Finished work is kept: run it again to pick up where it left off.
                </p>
              )}
              {failed && job.state !== "stopped" && (
                <div className="rounded-md border border-danger/40 bg-danger/5 p-3 text-sm text-danger">
                  <p className="font-semibold">
                    {job.state === "interrupted" ? "The last step was interrupted" : `The ${job.name?.replaceAll("_", " ")} step failed`}
                  </p>
                  <p className="mt-1 break-words text-xs">{job.error || job.message}</p>
                  <p className="mt-1 text-xs">Run the step again: finished work is kept, so it picks up where it stopped.</p>
                </div>
              )}
              {actionError && <p className="text-sm text-danger">{actionError}</p>}

              {!prepared && (
                <div className="space-y-2">
                  {notesField}
                  <div className="flex flex-wrap gap-2">
                    <button type="button" disabled={busy} onClick={() => start("make", withNotes)} className={buttonPrimary}>
                      {running && job.name === "make" ? "Making the episode..." : "Make the episode"}
                    </button>
                    {/* Stops after the fact-check so the script can be read (and edited) before any voice credits are spent. */}
                    <button type="button" disabled={busy} onClick={() => start("prepare", withNotes)} className={buttonSecondary}>
                      {running && job.name === "prepare"
                        ? "Writing the script..."
                        : failed && job.name === "prepare"
                          ? "Retry"
                          : "Write the script"}
                    </button>
                    {!steps.markdown && (
                      <button type="button" disabled={busy} onClick={() => start("build_sources")} className={buttonSecondary}>
                        {running && job.name === "sources" ? "Building..." : "Build source only"}
                      </button>
                    )}
                  </div>
                  <p className="text-xs text-textSecondary">
                    Make the episode goes straight through to the finished audio. Write the script stops before voicing:{" "}
                    {weekly
                      ? `Builds the recap and the ${episode.previewLabel || `Week ${episode.previewWeek}`} preview, generates the cover, writes and fact-checks the script, then stops so you can read it before it's voiced (about 15 minutes). Voicing is the next step. Previewing locks that game's lines and picks, the same as the old export did, even if it has already been played.`
                      : "Builds the source from your data, generates the cover, writes and fact-checks the script, then stops so you can read it before it's voiced (about 10 minutes). Voicing is the next step."}{" "}
                    Nothing is published until you say so.
                    {!steps.markdown &&
                      ` Build source only makes just the markdown, without writing the script or using voice credits, so you can read it first${weekly ? " (it locks the preview's lines and picks too)" : ""}.`}
                  </p>
                  {steps.markdown && !running && (
                    <SourceDocuments
                      key={`${slug}-${mediaVersion}`}
                      dynastyId={dynastyId}
                      seasonId={seasonId}
                      slug={slug}
                      filePrefix={`${episode.year}_${slug}`}
                    />
                  )}
                </div>
              )}

              {prepared && (
                <div className="space-y-3">
                  <SourceDocuments
                    key={`${slug}-${mediaVersion}`}
                    dynastyId={dynastyId}
                    seasonId={seasonId}
                    slug={slug}
                    filePrefix={`${episode.year}_${slug}`}
                  />
                  {factCheck?.report && (
                    <Collapsible title={`Fact-check report${factCheckSummary ? ` (${factCheckSummary})` : ""}`}>
                      {factCheck.issues?.length ? (
                        <FactCheckList issues={factCheck.issues} locked={busy} onToggle={toggleFix} />
                      ) : (
                        <pre className="max-h-96 overflow-auto whitespace-pre-wrap text-xs text-textSecondary">{factCheck.report}</pre>
                      )}
                    </Collapsible>
                  )}
                  <ScriptEditor
                    key={`${slug}-${mediaVersion}-${scriptVersion}`}
                    dynastyId={dynastyId}
                    seasonId={seasonId}
                    slug={slug}
                    locked={busy}
                    onSaved={load}
                  />
                  {edit?.enabled && (
                    <>
                      {edit.report && (
                        <Collapsible title="What Claude Code changed">
                          <pre className="max-h-96 overflow-auto whitespace-pre-wrap text-xs text-textSecondary">{edit.report}</pre>
                          {edit.canUndo && (
                            <button type="button" disabled={busy} onClick={undoEdit} className={clsx(buttonSecondary, "mt-3")}>
                              Undo the edit
                            </button>
                          )}
                        </Collapsible>
                      )}
                      {notesField}
                      <button type="button" disabled={busy} onClick={() => start("edit", withNotes)} className={buttonSecondary}>
                        {running && job.name === "edit" ? "Checking the script..." : steps.edit ? "Check the script again" : "Check the script"}
                      </button>
                    </>
                  )}
                </div>
              )}

              {needsAudio && (
                <div className="space-y-2 border-t border-border pt-4 dark:border-darkborder">
                  <div className="flex flex-wrap gap-2">
                  {needsEdit && (
                    <button type="button" disabled={busy} onClick={() => start("make", withNotes)} className={buttonPrimary}>
                      {running && job.name === "make"
                        ? "Working..."
                        : failed && job.name === "make"
                          ? "Retry the check, then make the audio"
                          : "Check the script, then make the audio"}
                    </button>
                  )}
                  <button
                    type="button"
                    disabled={busy}
                    onClick={() => start("produce", { redo: Boolean(episode.audioStale) })}
                    className={needsEdit ? buttonSecondary : buttonPrimary}
                  >
                    {/* Before the check is done, this button skips it, so it never reads as a retry of "make". */}
                    {running && (job.name === "produce" || (job.name === "make" && !needsEdit))
                      ? "Producing..."
                      : needsEdit
                        ? "Make the audio without the check"
                        : failed && ["produce", "make"].includes(job.name)
                          ? "Retry"
                          : episode.audioStale
                            ? "Produce the audio again"
                            : "Produce audio"}
                  </button>
                  </div>
                  <p className="text-xs text-textSecondary">
                    Voices and mixes the script (about 10 minutes, and it uses paid voice credits), then writes the
                    description. You can listen before anything is published.
                  </p>
                </div>
              )}

              {steps.audio && !episode.audioStale && (
                <div className="space-y-3 border-t border-border pt-4 dark:border-darkborder">
                  <AudioPlayer dynastyId={dynastyId} seasonId={seasonId} slug={slug} version={mediaVersion} />
                  {episode.description && (
                    <Collapsible title="Episode description">
                      <p className="whitespace-pre-wrap text-sm text-textSecondary">{episode.description}</p>
                    </Collapsible>
                  )}
                  <div className="flex flex-wrap items-end gap-3">
                    <label className="space-y-1">
                      <span className="block text-xs uppercase tracking-wide text-textSecondary">Episode number</span>
                      <input
                        type="number"
                        min="1"
                        value={steps.published ? episode.published.episode : episodeNumber === "" ? episode.suggestedEpisode ?? "" : episodeNumber}
                        onChange={(event) => setEpisodeNumber(event.target.value)}
                        disabled={steps.published}
                        className="w-24 rounded-md border border-border bg-transparent px-2 py-1.5 text-sm text-charcoal dark:border-darkborder dark:text-white"
                      />
                    </label>
                    <button type="button" disabled={busy} onClick={publish} className={buttonPrimary}>
                      {running && job.name === "publish" ? "Publishing..." : steps.published ? "Publish again (replaces)" : "Publish to the podcast feed"}
                    </button>
                  </div>
                </div>
              )}

              {steps.published && (
                <div className="rounded-md border border-success/40 bg-success/5 p-3 text-sm text-charcoal dark:text-white">
                  <p className="font-semibold text-success">Published</p>
                  <p className="mt-1 text-xs text-textSecondary">
                    Season {episode.published.season}, Episode {episode.published.episode}. Spotify picks it up from the feed on
                    its own; paste the episode link into the group chat once it appears.
                  </p>
                  <p className="mt-1 break-all font-mono text-xs text-textSecondary">{episode.feedUrl}</p>
                </div>
              )}
            </div>
          </div>
        )}

        {slug !== null && episode?.gamePreviews?.available && (
          <GamePreviews
            dynastyId={dynastyId}
            seasonId={seasonId}
            slug={slug}
            previews={episode.gamePreviews}
            published={Boolean(steps.published)}
            job={job}
            busy={busy}
            version={mediaVersion}
            onStart={start}
          />
        )}
      </div>
    </Card>
  );
}

export default PodcastEpisodePanel;
