import { createClient } from '@supabase/supabase-js';

const supabaseUrl = import.meta.env.VITE_SUPABASE_URL
  || 'https://etiyqwwqyvhchyvdneme.supabase.co';
const supabasePublishableKey = import.meta.env.VITE_SUPABASE_PUBLISHABLE_KEY
  || 'sb_publishable_bJHGwexwO6EQzPHy8iEZLg_LN1VA0gd';

export const supabase = createClient(supabaseUrl, supabasePublishableKey, {
  auth: {
    persistSession: true,
    autoRefreshToken: true,
    detectSessionInUrl: true,
  },
});

// Keep the existing admin UI call shape while switching the provider to Supabase Auth.
export const authClient = {
  getSession: () => supabase.auth.getSession(),
  signIn: {
    email: ({ email, password }: { email: string; password: string }) =>
      supabase.auth.signInWithPassword({ email, password }),
  },
  signOut: () => supabase.auth.signOut(),
  signUp: {
    email: ({ email, password }: { email: string; password: string }) =>
      supabase.auth.signUp({ email, password }),
  },
};

export const getAuthJWT = async () => {
  const { data } = await supabase.auth.getSession();
  return data.session?.access_token ?? null;
};
