import type { SupabaseClient } from '@supabase/supabase-js';

export interface Partner {
  id: string;
  legalName: string;
  status: 'pending' | 'active' | 'suspended';
  tradeLicenceNumber: string | null;
  contactName: string | null;
  contactEmail: string | null;
  contactPhone: string | null;
}

export interface Location {
  id: string;
  partnerId: string;
  name: string;
  emirate: string;
  address: string;
  status: 'pending' | 'approved' | 'suspended';
}

export interface Details {
  tradeLicenceNumber: string;
  contactName: string;
  contactEmail: string;
  contactPhone: string;
}

export interface NewLocation {
  name: string;
  emirate: string;
  address: string;
}

export interface Exercise {
  name: string;
  sets: number;
  reps: string;
}

export interface NewWorkout {
  title: string;
  level: 'beginner' | 'intermediate' | 'advanced';
  durationMin: number;
  category: string;
  source: 'own' | 'licensed' | 'trainer';
  exercises: Exercise[];
}

export interface Workout extends NewWorkout {
  id: string;
  status: 'pending' | 'approved' | 'hidden';
}

/** A program as the form sends it: each week is a list of workout ids, in order. */
export interface NewProgram {
  title: string;
  level: Workout['level'];
  source: Workout['source'];
  weeks: string[][];
}

export interface ProgramWorkout {
  week: number;
  position: number;
  workoutId: string;
  title: string;
  status: Workout['status'];
}

export interface Program {
  id: string;
  title: string;
  level: Workout['level'];
  source: Workout['source'];
  weeks: number;
  status: Workout['status'];
  workouts: ProgramWorkout[];
  /** Titles of workouts that must be approved before the program can be. */
  waitingOn: string[];
}

export interface OwnerLocation {
  id: string;
  partnerName: string;
  name: string;
  emirate: string;
  address: string;
  status: Location['status'];
}

/** Visits at one branch on one UAE day. No member details. */
export interface VisitCount {
  locationId: string;
  day: string;
  visits: number;
}

export interface OwnerAccount {
  partnerId: string;
  userId: string;
  email: string;
}

/** One person who may check members in at one branch. */
export interface StaffAccount {
  locationId: string;
  userId: string;
  email: string;
}

/** What is left before the dashboard opens: nothing, a code, or setting one up. */
export type SecondStep =
  | { needed: 'none' }
  | { needed: 'setup' }
  | { needed: 'code'; factorId: string };

export interface Setup {
  factorId: string;
  qrCode: string;
  secret: string;
}

/** An offline check-in that failed the server's check. No member details. */
export interface FlaggedVisit {
  id: string;
  partnerName: string;
  gymName: string;
  staffEmail: string | null;
  seenAt: string;
  reason: string;
}

/**
 * A member's report that a visit or membership is wrong. The member's own
 * words are in `note`. Visit fields are set for a visit, plan fields for a
 * membership.
 */
export interface RecordReport {
  id: string;
  kind: 'visit' | 'membership';
  status: 'open' | 'fixed' | 'not_a_mistake';
  note: string;
  reply: string | null;
  createdAt: string;
  resolvedAt: string | null;
  memberEmail: string | null;
  gymName: string | null;
  emirate: string | null;
  checkedInAt: string | null;
  planName: string | null;
  periodStart: string | null;
  periodEnd: string | null;
}

/** A Stripe renewal to cancel because the member erased their account. No member details. */
export interface BillingStop {
  subscriptionId: string;
  queuedAt: string;
  /** Null while it is still waiting. */
  stoppedAt: string | null;
  attempts: number;
  /** A Stripe error code, never a message. */
  lastError: string | null;
}

/** An event received from Stripe. */
export interface PaymentEvent {
  id: string;
  type: string;
  receivedAt: string;
}

/** One month's calculation. A "period" is one paid membership period. */
export interface SettlementRun {
  id: string;
  status: 'draft' | 'approved';
  sharePercent: number;
  periods: number;
  periodsWithoutPrice: number;
  periodsWithoutVisits: number;
  collected: number;
  gymsTotal: number;
  platformKept: number;
  /** Added to the gyms' amounts in this month. Below zero takes back. */
  correctionsTotal: number;
  /** Corrections changed after this draft was calculated. */
  needsRecalculation: boolean;
}

export interface SettlementPartner {
  partnerId: string;
  legalName: string;
  paidVisits: number;
  netAmount: number;
  correctionsAmount: number;
  settlementId: string;
  /** Null until a payout is recorded, or after it is cancelled. */
  payoutId: string | null;
  paidOn: string | null;
  reference: string | null;
}

/** One branch's share of an approved month, as its owner sees it. */
export interface StatementLine {
  month: string;
  sharePercent: number;
  partnerName: string;
  locationId: string;
  branchName: string;
  paidVisits: number;
  amount: number;
  paidOn: string | null;
  reference: string | null;
}

/** A fix to an approved month, as an administrator sees it. */
export interface Correction {
  id: string;
  partnerId: string;
  legalName: string;
  correctsMonth: string;
  amount: number;
  reason: string;
  used: number;
  waiting: number;
  withdrawn: boolean;
}

/** A correction used in an approved month, as the gym's owner sees it. */
export interface OwnerCorrection {
  month: string;
  sharePercent: number;
  partnerName: string;
  correctsMonth: string;
  amount: number;
  reason: string;
  paidOn: string | null;
  reference: string | null;
}

/** What the screens need. Tests replace it with a fake. */
export interface AdminApi {
  hasSession(): Promise<boolean>;
  signIn(email: string, password: string): Promise<void>;
  signOut(): Promise<void>;
  /** Calls back when the sign-in ends, also by itself. Returns how to stop. */
  onSignedOut(callback: () => void): () => void;
  secondStep(): Promise<SecondStep>;
  startSetup(): Promise<Setup>;
  verifyCode(factorId: string, code: string): Promise<void>;
  isAdmin(): Promise<boolean>;
  listPartners(): Promise<Partner[]>;
  listLocations(): Promise<Location[]>;
  addPartner(legalName: string): Promise<void>;
  saveDetails(partnerId: string, details: Details): Promise<void>;
  setPartnerStatus(partnerId: string, status: Partner['status']): Promise<void>;
  addLocation(partnerId: string, location: NewLocation): Promise<void>;
  setLocationStatus(locationId: string, status: Location['status']): Promise<void>;
  listWorkouts(): Promise<Workout[]>;
  addWorkout(workout: NewWorkout): Promise<void>;
  updateWorkout(workoutId: string, workout: NewWorkout): Promise<void>;
  setWorkoutStatus(workoutId: string, status: Workout['status']): Promise<void>;
  listPrograms(): Promise<Program[]>;
  addProgram(program: NewProgram): Promise<void>;
  updateProgram(programId: string, program: NewProgram): Promise<void>;
  setProgramStatus(programId: string, status: Program['status']): Promise<void>;
  isOwner(): Promise<boolean>;
  ownerLocations(): Promise<OwnerLocation[]>;
  visitCounts(from: string, to: string): Promise<VisitCount[]>;
  visitTimes(locationId: string, day: string): Promise<string[]>;
  ownerStatements(): Promise<StatementLine[]>;
  ownerCorrections(): Promise<OwnerCorrection[]>;
  listCorrections(): Promise<Correction[]>;
  /** The month is given as its first day. */
  addCorrection(partnerId: string, month: string, amount: number, reason: string): Promise<void>;
  withdrawCorrection(correctionId: string, reason: string): Promise<void>;
  listOwners(): Promise<OwnerAccount[]>;
  addOwner(partnerId: string, email: string): Promise<void>;
  removeOwner(partnerId: string, userId: string): Promise<void>;
  listStaff(): Promise<StaffAccount[]>;
  addStaff(locationId: string, email: string): Promise<void>;
  removeStaff(locationId: string, userId: string): Promise<void>;
  listFlaggedVisits(): Promise<FlaggedVisit[]>;
  /** Open reports first, then the latest answered ones. */
  listRecordReports(): Promise<RecordReport[]>;
  /** The visit or membership itself is never changed. */
  resolveRecordReport(
    id: string,
    outcome: 'fixed' | 'not_a_mistake',
    reply: string,
  ): Promise<void>;
  /** Waiting ones, then those finished in the last 30 days. */
  listBillingStops(): Promise<BillingStop[]>;
  /** The latest 100, newest first. */
  listPaymentEvents(): Promise<PaymentEvent[]>;
  /** Null until an administrator sets it. */
  gymShare(): Promise<number | null>;
  setGymShare(percent: number): Promise<void>;
  /** Months are given as their first day, "2026-01-01". Null if not calculated. */
  settlementRun(month: string): Promise<SettlementRun | null>;
  settlementPartners(runId: string): Promise<SettlementPartner[]>;
  calculateSettlement(month: string): Promise<void>;
  approveSettlement(runId: string): Promise<void>;
  recordPayout(settlementId: string, paidOn: string, reference: string): Promise<void>;
  cancelPayout(payoutId: string, reason: string): Promise<void>;
}

/**
 * The server gave no answer: the connection dropped, or something on the way
 * failed. A change may have been saved all the same.
 */
export class NoAnswer extends Error {}

export const noAnswerText =
  'No answer from the server. It may have been saved, so check before you try again.';

/** The sign-in service could not be reached, so nothing was wrong with what was typed. */
export const isOffline = (error: unknown) =>
  (error as { name?: string })?.name === 'AuthRetryableFetchError';

// Adding and editing a workout send the same values.
const workoutArgs = (workout: NewWorkout) => ({
  p_title: workout.title,
  p_level: workout.level,
  p_duration: workout.durationMin,
  p_category: workout.category,
  p_source: workout.source,
  p_exercises: workout.exercises,
});

// Adding and editing a program send the same values.
const programArgs = (program: NewProgram) => ({
  p_title: program.title,
  p_level: program.level,
  p_source: program.source,
  p_weeks: program.weeks,
});

// The database checks admin rights on every call. The page is not trusted.
export function supabaseApi(client: SupabaseClient): AdminApi {
  async function call<T>(name: string, args?: Record<string, unknown>): Promise<T> {
    const { data, error, status } = await client.rpc(name, args);
    if (error && (status === 0 || status >= 502)) throw new NoAnswer();
    if (error) throw error;
    return data as T;
  }

  /**
   * Every row of a list. The server cuts a long answer without an error
   * (`max_rows`, 1000), so the rows are counted and the rest fetched.
   */
  async function list<T extends unknown[]>(
    name: string,
    args?: Record<string, unknown>,
  ): Promise<T> {
    const rows: unknown[] = [];
    for (;;) {
      const { data, error, count } = await client
        .rpc(name, args, { count: 'exact' })
        .range(rows.length, rows.length + 999);
      if (error) throw error;
      rows.push(...data);
      if (data.length === 0 || rows.length >= (count ?? 0)) return rows as T;
    }
  }

  type Row = Record<string, string | null>;

  return {
    async hasSession() {
      const { data } = await client.auth.getSession();
      return data.session !== null;
    },
    async signIn(email, password) {
      const { error } = await client.auth.signInWithPassword({ email, password });
      if (error) throw error;
    },
    async signOut() {
      const { error } = await client.auth.signOut();
      // Without a connection the sign-in would stay in this tab. Remove it here.
      if (error) await client.auth.signOut({ scope: 'local' });
    },
    onSignedOut(callback) {
      const { data } = client.auth.onAuthStateChange((event) => {
        if (event === 'SIGNED_OUT') callback();
      });
      return () => data.subscription.unsubscribe();
    },
    // The database refuses dashboard actions until this level is reached.
    async secondStep() {
      const level = await client.auth.mfa.getAuthenticatorAssuranceLevel();
      if (level.error) throw level.error;
      if (level.data.currentLevel === 'aal2') return { needed: 'none' as const };
      const factors = await client.auth.mfa.listFactors();
      if (factors.error) throw factors.error;
      // `totp` lists only authenticators whose setup was finished.
      const factor = factors.data.totp[0];
      return factor
        ? { needed: 'code' as const, factorId: factor.id }
        : { needed: 'setup' as const };
    },
    async startSetup() {
      const factors = await client.auth.mfa.listFactors();
      if (factors.error) throw factors.error;
      // Clear a setup that was started and never finished.
      for (const factor of factors.data.all) {
        if (factor.status === 'unverified') {
          await client.auth.mfa.unenroll({ factorId: factor.id });
        }
      }
      const { data, error } = await client.auth.mfa.enroll({
        factorType: 'totp',
        friendlyName: 'Gym dashboard',
      });
      if (error) throw error;
      return { factorId: data.id, qrCode: data.totp.qr_code, secret: data.totp.secret };
    },
    async verifyCode(factorId, code) {
      const { error } = await client.auth.mfa.challengeAndVerify({ factorId, code });
      if (error) throw error;
    },
    isAdmin: () => call<boolean>('am_i_admin'),
    async listPartners() {
      const rows = await list<Row[]>('admin_list_partners');
      return rows.map((row) => ({
        id: row.id!,
        legalName: row.legal_name!,
        status: row.status as Partner['status'],
        tradeLicenceNumber: row.trade_licence_number,
        contactName: row.contact_name,
        contactEmail: row.contact_email,
        contactPhone: row.contact_phone,
      }));
    },
    async listLocations() {
      const rows = await list<Row[]>('admin_list_locations');
      return rows.map((row) => ({
        id: row.id!,
        partnerId: row.partner_id!,
        name: row.name!,
        emirate: row.emirate!,
        address: row.address!,
        status: row.status as Location['status'],
      }));
    },
    async addPartner(legalName) {
      await call('admin_add_partner', { p_legal_name: legalName });
    },
    async saveDetails(partnerId, details) {
      await call('admin_save_partner_details', {
        p_partner: partnerId,
        p_licence: details.tradeLicenceNumber,
        p_contact_name: details.contactName,
        p_email: details.contactEmail,
        p_phone: details.contactPhone,
      });
    },
    async setPartnerStatus(partnerId, status) {
      await call('admin_set_partner_status', { p_partner: partnerId, p_status: status });
    },
    async addLocation(partnerId, location) {
      await call('admin_add_location', {
        p_partner: partnerId,
        p_name: location.name,
        p_emirate: location.emirate,
        p_address: location.address,
      });
    },
    async setLocationStatus(locationId, status) {
      await call('admin_set_location_status', { p_location: locationId, p_status: status });
    },
    isOwner: () => call<boolean>('am_i_owner'),
    async ownerLocations() {
      const rows = await list<Row[]>('owner_list_locations');
      return rows.map((row) => ({
        id: row.id!,
        partnerName: row.partner_name!,
        name: row.name!,
        emirate: row.emirate!,
        address: row.address!,
        status: row.status as Location['status'],
      }));
    },
    async visitCounts(from, to) {
      const rows = await list<{ gym_location_id: string; day: string; visits: number }[]>(
        'owner_visit_counts',
        { p_from: from, p_to: to },
      );
      return rows.map((row) => ({
        locationId: row.gym_location_id,
        day: row.day,
        visits: row.visits,
      }));
    },
    async visitTimes(locationId, day) {
      const rows = await list<{ checked_in_at: string }[]>('owner_visit_times', {
        p_location: locationId,
        p_day: day,
      });
      return rows.map((row) => row.checked_in_at);
    },
    async ownerStatements() {
      const rows = await list<
        {
          month: string;
          gym_share_percent: number;
          partner_name: string;
          gym_location_id: string;
          branch_name: string;
          paid_visits: number;
          amount: number;
          paid_on: string | null;
          payout_reference: string | null;
        }[]
      >('owner_statements');
      return rows.map((row) => ({
        month: row.month,
        sharePercent: row.gym_share_percent,
        partnerName: row.partner_name,
        locationId: row.gym_location_id,
        branchName: row.branch_name,
        paidVisits: row.paid_visits,
        amount: row.amount,
        paidOn: row.paid_on,
        reference: row.payout_reference,
      }));
    },
    async ownerCorrections() {
      const rows = await list<
        {
          month: string;
          gym_share_percent: number;
          partner_name: string;
          corrects_month: string;
          amount: number;
          reason: string;
          paid_on: string | null;
          payout_reference: string | null;
        }[]
      >('owner_corrections');
      return rows.map((row) => ({
        month: row.month,
        sharePercent: row.gym_share_percent,
        partnerName: row.partner_name,
        correctsMonth: row.corrects_month,
        amount: row.amount,
        reason: row.reason,
        paidOn: row.paid_on,
        reference: row.payout_reference,
      }));
    },
    async listCorrections() {
      const rows = await list<
        {
          id: string;
          partner_id: string;
          legal_name: string;
          corrects_month: string;
          amount: number;
          reason: string;
          used: number;
          waiting: number;
          withdrawn_at: string | null;
        }[]
      >('admin_list_corrections');
      return rows.map((row) => ({
        id: row.id,
        partnerId: row.partner_id,
        legalName: row.legal_name,
        correctsMonth: row.corrects_month,
        amount: row.amount,
        reason: row.reason,
        used: row.used,
        waiting: row.waiting,
        withdrawn: row.withdrawn_at !== null,
      }));
    },
    async addCorrection(partnerId, month, amount, reason) {
      await call('admin_add_correction', {
        p_partner: partnerId,
        p_month: month,
        p_amount: amount,
        p_reason: reason,
      });
    },
    async withdrawCorrection(correctionId, reason) {
      await call('admin_withdraw_correction', { p_correction: correctionId, p_reason: reason });
    },
    async listOwners() {
      const rows = await list<Row[]>('admin_list_owners');
      return rows.map((row) => ({
        partnerId: row.partner_id!,
        userId: row.user_id!,
        email: row.email!,
      }));
    },
    async addOwner(partnerId, email) {
      await call('admin_add_owner', { p_partner: partnerId, p_email: email });
    },
    async removeOwner(partnerId, userId) {
      await call('admin_remove_owner', { p_partner: partnerId, p_user: userId });
    },
    async listStaff() {
      const rows = await list<Row[]>('admin_list_staff');
      return rows.map((row) => ({
        locationId: row.gym_location_id!,
        userId: row.user_id!,
        email: row.email!,
      }));
    },
    async addStaff(locationId, email) {
      await call('admin_add_staff', { p_location: locationId, p_email: email });
    },
    async removeStaff(locationId, userId) {
      await call('admin_remove_staff', { p_location: locationId, p_user: userId });
    },
    async listFlaggedVisits() {
      const rows = await list<Row[]>('admin_list_offline_rejections');
      return rows.map((row) => ({
        id: row.id!,
        partnerName: row.partner_name!,
        gymName: row.gym_name!,
        staffEmail: row.staff_email,
        seenAt: row.seen_at!,
        reason: row.reason!,
      }));
    },
    async listRecordReports() {
      const rows = await list<Row[]>('admin_list_record_reports');
      return rows.map((row) => ({
        id: row.id!,
        kind: row.kind as RecordReport['kind'],
        status: row.status as RecordReport['status'],
        note: row.note!,
        reply: row.reply,
        createdAt: row.created_at!,
        resolvedAt: row.resolved_at,
        memberEmail: row.member_email,
        gymName: row.gym_name,
        emirate: row.emirate,
        checkedInAt: row.checked_in_at,
        planName: row.plan_name,
        periodStart: row.period_start,
        periodEnd: row.period_end,
      }));
    },
    async resolveRecordReport(id, outcome, reply) {
      await call('admin_resolve_record_report', {
        p_report: id,
        p_outcome: outcome,
        p_reply: reply,
      });
    },
    async listBillingStops() {
      const rows = await list<Row[]>('admin_list_billing_stops');
      return rows.map((row) => ({
        subscriptionId: row.stripe_subscription_id!,
        queuedAt: row.queued_at!,
        stoppedAt: row.stopped_at,
        attempts: Number(row.attempts),
        lastError: row.last_error,
      }));
    },
    async listPaymentEvents() {
      const rows = await list<Row[]>('admin_list_payment_events');
      return rows.map((row) => ({ id: row.id!, type: row.type!, receivedAt: row.received_at! }));
    },
    async listWorkouts() {
      const rows = await list<(Omit<Workout, 'durationMin'> & { duration_min: number })[]>(
        'admin_list_workouts',
      );
      return rows.map(({ duration_min, ...row }) => ({ ...row, durationMin: duration_min }));
    },
    async addWorkout(workout) {
      await call('admin_add_workout', workoutArgs(workout));
    },
    async updateWorkout(workoutId, workout) {
      await call('admin_update_workout', { p_workout: workoutId, ...workoutArgs(workout) });
    },
    async setWorkoutStatus(workoutId, status) {
      await call('admin_set_workout_status', { p_workout: workoutId, p_status: status });
    },
    async listPrograms() {
      const rows = await list<
        (Omit<Program, 'workouts' | 'waitingOn'> & {
          workouts: { week: number; position: number; workout_id: string; title: string; status: Workout['status'] }[];
          waiting_on: string[];
        })[]
      >('admin_list_programs');
      return rows.map(({ workouts, waiting_on, ...row }) => ({
        ...row,
        workouts: workouts.map(({ workout_id, ...slot }) => ({ ...slot, workoutId: workout_id })),
        waitingOn: waiting_on,
      }));
    },
    async addProgram(program) {
      await call('admin_add_program', programArgs(program));
    },
    async updateProgram(programId, program) {
      await call('admin_update_program', { p_program: programId, ...programArgs(program) });
    },
    async setProgramStatus(programId, status) {
      await call('admin_set_program_status', { p_program: programId, p_status: status });
    },
    gymShare: () => call<number | null>('admin_gym_share'),
    async setGymShare(percent) {
      await call('admin_set_gym_share', { p_percent: percent });
    },
    async settlementRun(month) {
      const [row] = await call<
        {
          id: string;
          status: SettlementRun['status'];
          gym_share_percent: number;
          memberships: number;
          memberships_without_price: number;
          memberships_without_visits: number;
          collected: number;
          gyms_total: number;
          platform_kept: number;
          corrections_total: number;
          needs_recalculation: boolean;
        }[]
      >('admin_settlement_run', { p_month: month });
      if (!row) return null;
      return {
        id: row.id,
        status: row.status,
        sharePercent: row.gym_share_percent,
        periods: row.memberships,
        periodsWithoutPrice: row.memberships_without_price,
        periodsWithoutVisits: row.memberships_without_visits,
        collected: row.collected,
        gymsTotal: row.gyms_total,
        platformKept: row.platform_kept,
        correctionsTotal: row.corrections_total,
        needsRecalculation: row.needs_recalculation,
      };
    },
    async settlementPartners(runId) {
      const rows = await list<
        {
          partner_id: string;
          legal_name: string;
          paid_visits: number;
          net_amount: number;
          settlement_id: string;
          payout_id: string | null;
          paid_on: string | null;
          payout_reference: string | null;
          corrections_amount: number;
        }[]
      >('admin_settlement_partners', { p_run: runId });
      return rows.map((row) => ({
        partnerId: row.partner_id,
        legalName: row.legal_name,
        paidVisits: row.paid_visits,
        netAmount: row.net_amount,
        correctionsAmount: row.corrections_amount,
        settlementId: row.settlement_id,
        payoutId: row.payout_id,
        paidOn: row.paid_on,
        reference: row.payout_reference,
      }));
    },
    async calculateSettlement(month) {
      await call('admin_calculate_settlement', { p_month: month });
    },
    async approveSettlement(runId) {
      await call('admin_approve_settlement', { p_run: runId });
    },
    async recordPayout(settlementId, paidOn, reference) {
      await call('admin_record_payout', {
        p_settlement: settlementId,
        p_paid_on: paidOn,
        p_reference: reference,
      });
    },
    async cancelPayout(payoutId, reason) {
      await call('admin_cancel_payout', { p_payout: payoutId, p_reason: reason });
    },
  };
}
