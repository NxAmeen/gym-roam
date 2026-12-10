import { createClient } from '@supabase/supabase-js';
import { StrictMode } from 'react';
import { createRoot } from 'react-dom/client';

import { supabaseApi } from './api';
import { App } from './App';
import './styles.css';

const url = import.meta.env.VITE_SUPABASE_URL;
// The publishable key is meant for browsers. Never put the service role key here.
const key = import.meta.env.VITE_SUPABASE_PUBLISHABLE_KEY;

const root = createRoot(document.getElementById('root')!);

if (!url || !key) {
  root.render(
    <p>Not configured. Set VITE_SUPABASE_URL and VITE_SUPABASE_PUBLISHABLE_KEY.</p>,
  );
} else {
  // sessionStorage: closing the tab signs the administrator out.
  const client = createClient(url, key, { auth: { storage: window.sessionStorage } });
  root.render(
    <StrictMode>
      <App api={supabaseApi(client)} />
    </StrictMode>,
  );
}
