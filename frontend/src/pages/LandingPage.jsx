import { Link } from "react-router-dom";
import { clsx } from "clsx";

// Faint yard lines and hash marks behind the dark bands, so they read as a field without an image.
const FIELD_PATTERN = {
  backgroundImage: [
    "repeating-linear-gradient(90deg, rgba(255,255,255,0.06) 0 1px, transparent 1px 96px)",
    "repeating-linear-gradient(90deg, rgba(255,255,255,0.05) 0 1px, transparent 1px 19.2px)",
  ].join(", "),
  backgroundSize: "100% 100%, 100% 10px",
  backgroundPosition: "0 0, 0 22%",
  backgroundRepeat: "repeat, repeat-x",
};

const PILLARS = [
  {
    key: "dynasty",
    eyebrow: "Dynasty Tracker",
    title: "Every season, on the record",
    copy: "A league-wide home for a multi-season dynasty: every coach, every game, every poll.",
    accent: "burnt",
    icon: "fa-trophy",
    features: [
      { icon: "fa-rotate", text: "League sync pulls rosters, box scores, polls and injuries in automatically" },
      { icon: "fa-camera", text: "Box-score screenshots are read for you and checked before anything saves" },
      { icon: "fa-ranking-star", text: "Top 25, conference standings, Heisman watch and All-Americans by week" },
      { icon: "fa-fire", text: "Rivalry records, team ratings and stat leaders for every school" },
    ],
    cta: { authed: { to: "/dynasty", label: "Open Dynasty" }, guest: { to: "/auth/signup", label: "Start a Dynasty" } },
  },
  {
    key: "roster",
    eyebrow: "Roster Planner",
    title: "Build the depth chart you mean",
    copy: "Position boards for your own program, from the starters down to next year's class.",
    accent: "olive",
    icon: "fa-clipboard-list",
    features: [
      { icon: "fa-grip-lines", text: "Drag players into ordered slots, with reserves below the line" },
      { icon: "fa-user-plus", text: "Track recruits and signings alongside the players you already have" },
      { icon: "fa-flag", text: "Flag position changes, redshirts and players to watch" },
      { icon: "fa-graduation-cap", text: "See class balance and graduation gaps before they hurt" },
    ],
    cta: { authed: { to: "/teams", label: "My Teams" }, guest: { to: "/auth/signup", label: "Build a Board" } },
  },
];

const WEEK_STEPS = [
  { icon: "fa-gamepad", title: "Play", copy: "Coaches play their games. Recordings and results land in one inbox." },
  { icon: "fa-rotate", title: "Sync", copy: "The league sync brings in every score, stat line and poll." },
  { icon: "fa-magnifying-glass-chart", title: "Review", copy: "Check the numbers, write the game stories, update the boards." },
  { icon: "fa-microphone-lines", title: "Recap", copy: "A recap and preview show for the group chat, ready by Monday." },
];

const HIGHLIGHTS = [
  { icon: "fa-rotate", label: "League data syncs automatically" },
  { icon: "fa-camera", label: "Box scores read from screenshots" },
  { icon: "fa-ranking-star", label: "Polls and standings every week" },
  { icon: "fa-microphone-lines", label: "A recap show after every week" },
];

function SectionTitle({ eyebrow, title }) {
  return (
    <div className="mb-6 flex flex-col gap-1">
      <p className="font-crayon text-xs uppercase tracking-[0.2em] text-textSecondary dark:text-white/60">{eyebrow}</p>
      <div className="flex items-center gap-3">
        <h2 className="font-varsity text-2xl uppercase tracking-[0.06em] md:text-3xl">{title}</h2>
        <span className="h-px flex-1 bg-border dark:bg-darkborder" />
      </div>
    </div>
  );
}

function PrimaryButton({ to, children, className }) {
  return (
    <Link
      to={to}
      className={clsx(
        "inline-flex items-center justify-center gap-2 rounded-md bg-burnt px-5 py-2.5 text-sm font-semibold text-white shadow-card transition hover:-translate-y-0.5 hover:bg-[#C96A3A]",
        className,
      )}
    >
      {children}
    </Link>
  );
}

function GhostButton({ to, children }) {
  return (
    <Link
      to={to}
      className="inline-flex items-center justify-center gap-2 rounded-md border border-white/30 px-5 py-2.5 text-sm font-semibold text-white transition hover:bg-white/10"
    >
      {children}
    </Link>
  );
}

const ratingColor = (value) => (value >= 90 ? "bg-success" : value >= 80 ? "bg-warning" : "bg-burnt");

function PreviewRating({ label, value }) {
  return (
    <div className="rounded-md bg-white/10 px-2.5 pb-2 pt-1.5">
      <div className="flex items-baseline justify-between">
        <span className="font-crayon text-[10px] uppercase tracking-[0.15em] text-white/60">{label}</span>
        <span className="font-varsity text-lg leading-none">{value}</span>
      </div>
      <div className="mt-1.5 h-1 overflow-hidden rounded-full bg-white/15">
        <div className={clsx("h-full rounded-full", ratingColor(value))} style={{ width: `${value}%` }} />
      </div>
    </div>
  );
}

function PreviewGame({ away, awayScore, home, homeScore, status, winner }) {
  return (
    <div className="flex items-center gap-3 px-3 py-2 text-sm">
      <div className="min-w-0 flex-1 space-y-0.5">
        {[
          [away, awayScore, winner === "away"],
          [home, homeScore, winner === "home"],
        ].map(([name, score, won]) => (
          <div key={name} className="flex items-center justify-between gap-2">
            <span className={clsx("truncate", won ? "font-semibold" : "text-textSecondary dark:text-white/60")}>{name}</span>
            <span className={clsx("font-varsity", won ? "" : "text-textSecondary dark:text-white/60")}>{score}</span>
          </div>
        ))}
      </div>
      <span className="w-12 shrink-0 text-right text-[10px] font-semibold uppercase tracking-wide text-textSecondary dark:text-white/50">
        {status}
      </span>
    </div>
  );
}

// An illustration of the dashboard in the app's own styles, with made-up teams.
function DashboardPreview() {
  return (
    <div className="relative mx-auto w-full max-w-md lg:max-w-none" aria-hidden="true">
      <div className="absolute -inset-4 rounded-3xl bg-burnt/20 blur-3xl" />
      <div className="relative overflow-hidden rounded-xl border border-white/10 bg-surface text-textPrimary shadow-2xl dark:bg-darksurface dark:text-white">
        <div className="bg-charcoal px-4 py-3 text-white">
          <p className="font-crayon text-[10px] uppercase tracking-[0.2em] text-white/60">Your Dynasty</p>
          <p className="flex items-baseline gap-3 font-varsity uppercase tracking-[0.06em]">
            <span className="text-xl">2029 Season</span>
            <span className="text-sm text-burnt">Week 8</span>
          </p>
        </div>

        <div className="grid gap-3 p-4 sm:grid-cols-5">
          <div className="sm:col-span-3">
            <div className="rounded-lg bg-charcoal p-3 text-white">
              <div className="flex items-center justify-between">
                <div>
                  <p className="font-varsity text-base uppercase tracking-[0.06em]">Coastal State</p>
                  <p className="text-[11px] text-white/60">6-1 · 4-0 Conf · #14</p>
                </div>
                <span className="flex h-9 w-9 items-center justify-center rounded-full bg-burnt font-varsity text-sm">CS</span>
              </div>
              <div className="mt-3 grid grid-cols-3 gap-1.5">
                <PreviewRating label="OVR" value={86} />
                <PreviewRating label="OFF" value={91} />
                <PreviewRating label="DEF" value={82} />
              </div>
            </div>
            <div className="mt-2 grid grid-cols-2 gap-1.5">
              <div className="rounded-md border-l-[3px] border-burnt bg-charcoal/[0.04] px-2.5 py-1.5 dark:bg-white/5">
                <p className="text-[10px] font-semibold uppercase tracking-wide text-textSecondary dark:text-white/60">
                  <i className="fa-solid fa-football mr-1 text-burnt" />
                  Passing
                </p>
                <p className="font-varsity text-lg leading-tight">
                  2,184<span className="ml-1 text-[10px] text-textSecondary dark:text-white/60">YDS</span>
                </p>
              </div>
              <div className="rounded-md border-l-[3px] border-olive bg-charcoal/[0.04] px-2.5 py-1.5 dark:bg-white/5">
                <p className="text-[10px] font-semibold uppercase tracking-wide text-textSecondary dark:text-white/60">
                  <i className="fa-solid fa-bolt mr-1 text-olive" />
                  Sacks
                </p>
                <p className="font-varsity text-lg leading-tight">
                  9.5<span className="ml-1 text-[10px] text-textSecondary dark:text-white/60">SCK</span>
                </p>
              </div>
            </div>
          </div>

          <div className="sm:col-span-2">
            <p className="mb-1.5 font-varsity text-[10px] uppercase tracking-[0.18em] text-textSecondary dark:text-white/60">
              Top 25
            </p>
            <ol className="space-y-1 text-sm">
              {[
                ["Northfield", "7-0"],
                ["Ridgemont", "7-0"],
                ["Bayside Tech", "6-1"],
                ["Granite U", "6-1"],
              ].map(([name, record], i) => (
                <li key={name} className="flex items-center gap-2">
                  <span className="w-4 font-varsity text-xs text-textSecondary dark:text-white/50">{i + 1}</span>
                  <span className="flex-1 truncate">{name}</span>
                  <span className="text-xs text-textSecondary dark:text-white/50">{record}</span>
                </li>
              ))}
            </ol>
          </div>
        </div>

        <div className="divide-y divide-border border-t border-border dark:divide-darkborder dark:border-darkborder">
          <PreviewGame away="Coastal State" awayScore={31} home="Pine Valley" homeScore={24} status="Final" winner="away" />
          <PreviewGame away="Ridgemont" awayScore={17} home="Lakeshore" homeScore={20} status="Final" winner="home" />
        </div>
      </div>
    </div>
  );
}

function PillarCard({ pillar, authed }) {
  const cta = authed ? pillar.cta.authed : pillar.cta.guest;
  const isBurnt = pillar.accent === "burnt";

  return (
    <div className="flex flex-col overflow-hidden rounded-xl border border-border bg-surface shadow-card dark:border-darkborder dark:bg-darksurface">
      <div className={clsx("h-1", isBurnt ? "bg-burnt" : "bg-olive")} />
      <div className="flex flex-1 flex-col p-6 md:p-7">
        <div className="flex items-center gap-3">
          <span
            className={clsx(
              "flex h-11 w-11 items-center justify-center rounded-lg text-lg text-white",
              isBurnt ? "bg-burnt" : "bg-olive",
            )}
          >
            <i className={clsx("fa-solid", pillar.icon)} />
          </span>
          <div>
            <p className="font-crayon text-[11px] uppercase tracking-[0.2em] text-textSecondary dark:text-white/60">
              {pillar.eyebrow}
            </p>
            <h3 className="font-varsity text-xl uppercase tracking-[0.06em]">{pillar.title}</h3>
          </div>
        </div>
        <p className="mt-4 text-sm text-textSecondary dark:text-white/70">{pillar.copy}</p>
        <ul className="mt-5 flex-1 space-y-3">
          {pillar.features.map((feature) => (
            <li key={feature.text} className="flex gap-3 text-sm">
              <i
                className={clsx(
                  "fa-solid mt-0.5 w-4 shrink-0 text-center",
                  feature.icon,
                  isBurnt ? "text-burnt" : "text-olive",
                )}
              />
              <span>{feature.text}</span>
            </li>
          ))}
        </ul>
        <Link
          to={cta.to}
          className={clsx(
            "mt-6 inline-flex items-center gap-2 self-start text-sm font-semibold transition hover:gap-3",
            isBurnt ? "text-burnt" : "text-olive dark:text-[#9BB089]",
          )}
        >
          {cta.label}
          <i className="fa-solid fa-arrow-right text-xs" />
        </Link>
      </div>
    </div>
  );
}

function LandingPage() {
  const authed = Boolean(localStorage.getItem("jwt"));

  return (
    // Break out of Layout's padding so the dark bands run edge to edge.
    <div className="-mx-4 -mt-4">
      <section className="relative overflow-hidden bg-charcoal text-white">
        <div className="absolute inset-0" style={FIELD_PATTERN} />
        <div className="absolute inset-0 bg-gradient-to-br from-transparent via-transparent to-olive/40" />
        <div className="relative mx-auto grid max-w-6xl items-center gap-12 px-4 py-14 md:py-20 lg:grid-cols-2">
          <div>
            <p className="inline-flex items-center gap-2 rounded-full border border-white/15 bg-white/5 px-3 py-1 font-crayon text-xs uppercase tracking-[0.2em] text-white/70">
              <i className="fa-solid fa-football text-burnt" />
              College football dynasty HQ
            </p>
            <h1 className="mt-5 font-varsity text-4xl uppercase leading-[1.1] tracking-[0.04em] md:text-5xl">
              Run your program
              <span className="block text-burnt">like a front office.</span>
            </h1>
            <p className="mt-5 max-w-xl text-base text-white/75 md:text-lg">
              Depth charts, recruiting boards and a complete record of your league, week by week. Built for the film
              room, not the merch shop.
            </p>
            <div className="mt-8 flex flex-wrap gap-3">
              {authed ? (
                <>
                  <PrimaryButton to="/dynasty">
                    Open Dynasty <i className="fa-solid fa-arrow-right text-xs" />
                  </PrimaryButton>
                  <GhostButton to="/teams">My Teams</GhostButton>
                </>
              ) : (
                <>
                  <PrimaryButton to="/auth/signup">
                    Get Started <i className="fa-solid fa-arrow-right text-xs" />
                  </PrimaryButton>
                  <GhostButton to="/auth/login">Log In</GhostButton>
                </>
              )}
            </div>
          </div>
          <DashboardPreview />
        </div>

        <div className="relative border-t border-white/10 bg-black/20">
          <ul className="mx-auto grid max-w-6xl grid-cols-1 gap-x-6 gap-y-3 px-4 py-5 sm:grid-cols-2 lg:grid-cols-4">
            {HIGHLIGHTS.map((item) => (
              <li key={item.label} className="flex items-center gap-3 text-sm text-white/80">
                <i className={clsx("fa-solid w-4 text-center text-burnt", item.icon)} />
                {item.label}
              </li>
            ))}
          </ul>
        </div>
      </section>

      <section className="mx-auto max-w-6xl px-4 py-16">
        <SectionTitle eyebrow="Two playbooks" title="One place for the whole program" />
        <div className="grid gap-6 md:grid-cols-2">
          {PILLARS.map((pillar) => (
            <PillarCard key={pillar.key} pillar={pillar} authed={authed} />
          ))}
        </div>
      </section>

      <section className="border-y border-border bg-surface dark:border-darkborder dark:bg-darksurface">
        <div className="mx-auto max-w-6xl px-4 py-16">
          <SectionTitle eyebrow="Game week" title="How a week runs" />
          <ol className="grid gap-4 sm:grid-cols-2 lg:grid-cols-4">
            {WEEK_STEPS.map((step, i) => (
              <li
                key={step.title}
                className="relative rounded-xl border border-border bg-warmgray/50 p-5 dark:border-darkborder dark:bg-darkbg/60"
              >
                <div className="flex items-center justify-between">
                  <span className="flex h-10 w-10 items-center justify-center rounded-full bg-charcoal text-white dark:bg-white/10">
                    <i className={clsx("fa-solid", step.icon)} />
                  </span>
                  <span className="font-varsity text-3xl text-border dark:text-white/15">0{i + 1}</span>
                </div>
                <h3 className="mt-4 font-varsity text-lg uppercase tracking-[0.06em]">{step.title}</h3>
                <p className="mt-1 text-sm text-textSecondary dark:text-white/70">{step.copy}</p>
              </li>
            ))}
          </ol>
        </div>
      </section>

      <section className="mx-auto max-w-6xl px-4 py-16">
        <div className="relative overflow-hidden rounded-2xl bg-charcoal px-6 py-10 text-white shadow-card md:px-12">
          <div className="absolute inset-0" style={FIELD_PATTERN} />
          <div className="absolute inset-0 bg-gradient-to-r from-transparent to-burnt/30" />
          <div className="relative flex flex-col items-start justify-between gap-6 md:flex-row md:items-center">
            <div>
              <p className="font-chalk text-lg text-white/70">Kickoff is Saturday.</p>
              <h2 className="font-varsity text-2xl uppercase tracking-[0.06em] md:text-3xl">
                {authed ? "Your league is waiting" : "Get your program in order"}
              </h2>
            </div>
            {authed ? (
              <PrimaryButton to="/dynasty">
                Go to Dashboard <i className="fa-solid fa-arrow-right text-xs" />
              </PrimaryButton>
            ) : (
              <PrimaryButton to="/auth/signup">
                Create an Account <i className="fa-solid fa-arrow-right text-xs" />
              </PrimaryButton>
            )}
          </div>
        </div>
      </section>

      <footer className="border-t border-border dark:border-darkborder">
        <div className="mx-auto flex max-w-6xl flex-col items-center justify-between gap-2 px-4 py-6 text-xs text-textSecondary dark:text-white/50 sm:flex-row">
          <span className="font-varsity uppercase tracking-[0.08em] text-charcoal dark:text-white">NCAA Planner</span>
          <span>Not affiliated with the NCAA or EA Sports.</span>
        </div>
      </footer>
    </div>
  );
}

export default LandingPage;
