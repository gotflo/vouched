/** A date, milliseconds since 1970, or an ISO string. With an hour and no zone, it is local time. */
export type Time = Date | number | string;

/** One value and its time. A missing value is `null`. */
export type Sample =
  | readonly [time: Time, value: number | null | undefined]
  | { readonly time: Time; readonly value?: number | null };

/** The same, for long series already in columns. */
export interface Columns {
  readonly times: ArrayLike<Time>;
  readonly values: ArrayLike<number | null | undefined>;
}

export type Quality = 'good' | 'unchecked' | 'suspect' | 'refused';

/** Why a value is not good. These names never change. */
export type Reason =
  | 'missing'
  | 'notFinite'
  | 'placeholder'
  | 'maybePlaceholder'
  | 'outOfRange'
  | 'timeBackwards'
  | 'timeRepeated'
  | 'spike'
  | 'stuck'
  | 'learning'
  | 'lowCoverage';

/** A value with its verdict. */
export interface Reading {
  time: Date;
  /** The value, or `null` when it is refused. Never zero by default. */
  value: number | null;
  /** What the sensor said, even when it is refused. */
  raw: number | null;
  quality: Quality;
  /** Empty when the value is good. */
  reasons: Reason[];
  /** The QARTOD flag: 1 good, 2 not checked, 3 suspect, 4 bad, 9 missing. */
  qartod: 1 | 2 | 3 | 4 | 9;
  /** How long the sensor was silent just before, in milliseconds, when that is unusual. */
  silence?: number;
}

export type LeaveOut = 'nothing' | 'sure' | 'marked';

export interface Options {
  /** The name of the sensor, for the report. */
  source?: string;
  /** The limits of what is physically possible: only you know them. */
  min?: number;
  max?: number;
  /** The codes this sensor writes for "nothing", such as -127. */
  placeholders?: Iterable<number>;
  /**
   * What leaves the results: what is `'sure'` to be wrong (the default), all
   * that is `'marked'`, or `'nothing'`. The reasons stay the same, and what is
   * left out is refused.
   */
  leaveOut?: LeaveOut;
  /**
   * Rules kept from another audit, instead of learning them. Limits and codes
   * then go in the rules: see `adjustRules`.
   */
  rules?: Rules;
}

export interface Setting {
  name: string;
  /** Who decided it: you, the data, or nobody because the check is off. */
  decided: 'declared' | 'learned' | 'off';
  /** Why, in one plain sentence. */
  because: string;
  method?: string;
}

/** Something the data cannot settle, for a person to answer. */
export interface Question {
  about: string;
  text: string;
}

/**
 * What the signal is checked against. Plain JSON: keep it, send it, give it
 * back. The Dart package reads the same text.
 */
export interface Rules {
  learned?: boolean;
  cadence_s?: number;
  gap_s?: number;
  min?: number;
  max?: number;
  placeholders?: number[];
  doubtful?: number[];
  spike?: {
    limit: number;
    floor: number;
    before?: number;
    after?: number;
    slope?: boolean;
    longest?: number;
    sure?: boolean;
  };
  stuck_after?: number;
  leave_out?: LeaveOut;
  rests_at?: number;
  shared_times?: boolean;
  settings?: Setting[];
  questions?: Question[];
}

/** What the checks can see in this signal, and so what they cannot. */
export interface Sight {
  /** The size of a spike of one value seen 9 times out of 10. Absent when the check is off. */
  spike?: number;
  /** The same for two or three wrong values in a row. */
  run?: number;
  /** What the signal usually covers, from one end to the other. */
  range?: number;
  /** How many equal values in a row are seen as a stuck sensor. */
  stuck?: number;
  /** The silence that is seen as a gap, in milliseconds. */
  gap?: number;
}

/** Readings in a row with the same problem, or a silence. */
export interface Episode {
  what: Reason | 'gap';
  from: Date;
  to: Date;
  /** How many readings it holds, 0 for a silence. */
  count: number;
  /** The first value concerned. */
  example?: number;
}

/** A stay far from the usual level: a sensor out of place, or a real event. */
export interface Excursion {
  from: Date;
  to: Date;
  count: number;
  level: number;
  usual: number;
}

export interface Result {
  time: Date;
  /** `null` when too little was measured. */
  value: number | null;
  quality: Quality;
  reasons?: Reason[];
  method?: string;
  /** The share of the time really measured, from 0 to 1. */
  coverage?: number;
  /** The sensor, when one was named. */
  source?: string;
}

export interface Summary {
  from: Date;
  to: Date;
  /** The share of the time really measured, from 0 to 1. */
  coverage: number;
  /** The share of the result that each sensor gave, when they are named. */
  sources?: Record<string, number>;
  /** How many readings were used, among those seen. */
  used: number;
  seen: number;
  /** Each value counts for the time it covers. */
  mean: Result;
  min: Result;
  max: Result;
}

export interface Change {
  before: number | null;
  after: number | null;
}

/** What the checks change to a result. */
export interface Impact {
  mean: Change;
  highest: Change;
  lowest: Change;
  /** Each result that changes, in plain words. */
  changes: string[];
}

/** A part of the series whose results depend on a doubt. */
export interface Review {
  from: Date;
  to: Date;
  /**
   * How much the most affected result moves, where 1 is what the signal usually
   * covers. Absent when no value is left.
   */
  share?: number;
  impact: Impact;
}

export interface Part {
  from?: Time;
  to?: Time;
}

/** A whole series, checked against rules learned from itself. */
export interface Audit extends Iterable<Reading> {
  readonly length: number;
  /** The reading at this place, oldest first. A negative place counts from the end. */
  at(place: number): Reading | undefined;
  /** The QARTOD flag of every sample, for long series. */
  readonly qartod: Uint8Array;
  /** How many samples have each problem. */
  readonly counts: Partial<Record<Reason, number>>;
  /** Everything that happened, in order of time. */
  readonly episodes: Episode[];
  readonly excursions: Excursion[];
  readonly sight: Sight;
  readonly rules: Rules;
  /** Below `minCoverage` (0.5 by default), there is no mean. */
  summary(options?: Part & { minCoverage?: number }): Summary;
  /** Sums up each window of this size, in milliseconds. A million windows at most. */
  windows(size: number, options?: { minCoverage?: number }): Summary[];
  /** What the values left out would change in the mean, the highest and the lowest value. */
  impact(part?: Part): Impact;
  /**
   * The parts to look at first. `window` is in milliseconds, a day by default
   * when the series is long enough. `least` is the smallest move listed.
   */
  toReview(options?: { window?: number; least?: number }): Review[];
  /** Everything there is to know, in plain English. */
  report(): string;
  toString(): string;
  /** The report as plain data, for a program. */
  toJSON(): Record<string, unknown>;
}

/**
 * Checks data you already have. The settings are learned from the data. Give the samples in
 * the order they were read, oldest or newest first: a time that goes back is refused.
 */
export function audit(samples: Iterable<Sample> | Columns, options?: Options): Audit;

export interface GateOptions extends Options {
  /** How many samples are seen before the first judgement: 60 by default. */
  warmUp?: number;
  /** Called each time the rules are learned again. */
  onLearned?: (rules: Rules) => void;
}

/**
 * Checks a live stream, and learns on the way. Use one gate per sensor.
 *
 * Each verdict waits for the next three samples, because a spike only shows
 * once the signal has come back.
 */
export class Gate {
  constructor(options?: GateOptions);
  /** To keep them, wait for `onLearned`: before that, they hold no check yet. */
  readonly rules: Rules;
  /** Takes one sample, and returns the readings that are ready. */
  add(time: Time, value: number | null | undefined): Reading[];
  /** Whether the sensor should have spoken by now, on the clock of the samples. */
  isSilent(now: Time): boolean;
  /** Hands over the readings that still wait, if the sensor is silent. */
  tick(now: Time): Reading[];
  /** Hands over the readings that still wait. */
  close(): Reading[];
  /** Checks an async stream of samples: `for await (const r of gate.follow(stream))`. */
  follow(samples: AsyncIterable<Sample> | Iterable<Sample>): AsyncGenerator<Reading, void, undefined>;
}

/**
 * Adds what you know to rules already learned. Durations are in milliseconds. Codes are added
 * to those already there. The rest replaces what was learned.
 */
export function adjustRules(
  rules: Rules,
  changes: {
    min?: number;
    max?: number;
    placeholders?: Iterable<number>;
    doubtful?: Iterable<number>;
    cadence?: number;
    gap?: number;
    stuckAfter?: number;
    leaveOut?: LeaveOut;
  },
): Rules;
