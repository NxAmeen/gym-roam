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
  };
}
