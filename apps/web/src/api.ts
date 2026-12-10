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

/** What the screens need. Tests replace it with a fake. */
export interface AdminApi {
  hasSession(): Promise<boolean>;
  signIn(email: string, password: string): Promise<void>;
  signOut(): Promise<void>;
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
  setWorkoutStatus(workoutId: string, status: Workout['status']): Promise<void>;
}

// The database checks admin rights on every call. The page is not trusted.
export function supabaseApi(client: SupabaseClient): AdminApi {
  async function call<T>(name: string, args?: Record<string, unknown>): Promise<T> {
    const { data, error } = await client.rpc(name, args);
    if (error) throw error;
    return data as T;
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
      await client.auth.signOut();
    },
    isAdmin: () => call<boolean>('am_i_admin'),
    async listPartners() {
      const rows = await call<Row[]>('admin_list_partners');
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
      const rows = await call<Row[]>('admin_list_locations');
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
    async listWorkouts() {
      const rows = await call<(Omit<Workout, 'durationMin'> & { duration_min: number })[]>(
        'admin_list_workouts',
      );
      return rows.map(({ duration_min, ...row }) => ({ ...row, durationMin: duration_min }));
    },
    async addWorkout(workout) {
      await call('admin_add_workout', {
        p_title: workout.title,
        p_level: workout.level,
        p_duration: workout.durationMin,
        p_category: workout.category,
        p_source: workout.source,
        p_exercises: workout.exercises,
      });
    },
    async setWorkoutStatus(workoutId, status) {
      await call('admin_set_workout_status', { p_workout: workoutId, p_status: status });
    },
  };
}
