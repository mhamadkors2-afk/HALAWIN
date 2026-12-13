-- HALAWIN social and entertainment foundation; applied to Neon main.
CREATE TABLE IF NOT EXISTS public.live_rooms (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), code text NOT NULL UNIQUE,
 title varchar(120) NOT NULL, description text,
 status text NOT NULL DEFAULT 'closed' CHECK (status IN ('closed','scheduled','live','archived')),
 admin_only_publish boolean NOT NULL DEFAULT true, allow_comments boolean NOT NULL DEFAULT true,
 allow_reactions boolean NOT NULL DEFAULT true, allow_gifts boolean NOT NULL DEFAULT true,
 created_by uuid REFERENCES neon_auth."user"(id) ON DELETE SET NULL,
 scheduled_at timestamptz, started_at timestamptz, ended_at timestamptz,
 created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE IF NOT EXISTS public.live_room_comments (
 id bigserial PRIMARY KEY, room_id uuid NOT NULL REFERENCES public.live_rooms(id) ON DELETE CASCADE,
 user_id uuid NOT NULL REFERENCES neon_auth."user"(id) ON DELETE CASCADE,
 body varchar(500) NOT NULL CHECK (length(trim(body)) > 0),
 moderation_status text NOT NULL DEFAULT 'visible' CHECK (moderation_status IN ('visible','hidden','removed')),
 created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS live_room_comments_room_created_idx ON public.live_room_comments(room_id, created_at DESC);
CREATE TABLE IF NOT EXISTS public.live_room_reactions (
 id bigserial PRIMARY KEY, room_id uuid NOT NULL REFERENCES public.live_rooms(id) ON DELETE CASCADE,
 user_id uuid NOT NULL REFERENCES neon_auth."user"(id) ON DELETE CASCADE,
 reaction_code varchar(24) NOT NULL, created_at timestamptz NOT NULL DEFAULT now(),
 UNIQUE(room_id,user_id,reaction_code)
);
CREATE TABLE IF NOT EXISTS public.gift_catalog (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), code varchar(40) NOT NULL UNIQUE,
 title varchar(80) NOT NULL, icon_key varchar(120) NOT NULL,
 token_cost bigint NOT NULL CHECK (token_cost > 0), is_active boolean NOT NULL DEFAULT true,
 sort_order integer NOT NULL DEFAULT 0, created_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE IF NOT EXISTS public.live_room_gifts (
 id bigserial PRIMARY KEY, room_id uuid NOT NULL REFERENCES public.live_rooms(id) ON DELETE CASCADE,
 sender_user_id uuid NOT NULL REFERENCES neon_auth."user"(id) ON DELETE RESTRICT,
 gift_id uuid NOT NULL REFERENCES public.gift_catalog(id) ON DELETE RESTRICT,
 quantity integer NOT NULL DEFAULT 1 CHECK (quantity BETWEEN 1 AND 100),
 total_tokens bigint NOT NULL CHECK (total_tokens > 0),
 ledger_transaction_id uuid REFERENCES public.ledger_transactions(id) ON DELETE RESTRICT,
 created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS live_room_gifts_room_created_idx ON public.live_room_gifts(room_id, created_at DESC);
CREATE TABLE IF NOT EXISTS public.radio_channels (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), code varchar(40) NOT NULL UNIQUE,
 title varchar(120) NOT NULL, description text, stream_url text, cover_object_key text,
 is_active boolean NOT NULL DEFAULT false, sort_order integer NOT NULL DEFAULT 0,
 created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE IF NOT EXISTS public.radio_programs (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), channel_id uuid NOT NULL REFERENCES public.radio_channels(id) ON DELETE CASCADE,
 title varchar(120) NOT NULL, host_name varchar(120), description text,
 starts_at timestamptz NOT NULL, ends_at timestamptz NOT NULL CHECK (ends_at > starts_at),
 is_published boolean NOT NULL DEFAULT false, created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS radio_programs_schedule_idx ON public.radio_programs(channel_id, starts_at);
CREATE TABLE IF NOT EXISTS public.quiz_campaigns (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), title varchar(160) NOT NULL, description text,
 status text NOT NULL DEFAULT 'draft' CHECK (status IN ('draft','scheduled','active','closed','archived')),
 starts_at timestamptz, ends_at timestamptz, points_reward bigint NOT NULL DEFAULT 0 CHECK (points_reward >= 0),
 created_by uuid REFERENCES neon_auth."user"(id) ON DELETE SET NULL, created_at timestamptz NOT NULL DEFAULT now(),
 CHECK (ends_at IS NULL OR starts_at IS NULL OR ends_at > starts_at)
);
CREATE TABLE IF NOT EXISTS public.quiz_questions (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), campaign_id uuid NOT NULL REFERENCES public.quiz_campaigns(id) ON DELETE CASCADE,
 question_text text NOT NULL, options jsonb NOT NULL CHECK (jsonb_typeof(options)='array' AND jsonb_array_length(options)>=2),
 correct_option_index integer NOT NULL CHECK (correct_option_index>=0), sort_order integer NOT NULL DEFAULT 0,
 CHECK (correct_option_index < jsonb_array_length(options))
);
CREATE TABLE IF NOT EXISTS public.quiz_attempts (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), campaign_id uuid NOT NULL REFERENCES public.quiz_campaigns(id) ON DELETE CASCADE,
 user_id uuid NOT NULL REFERENCES neon_auth."user"(id) ON DELETE CASCADE,
 score integer NOT NULL DEFAULT 0 CHECK (score>=0), answers jsonb NOT NULL DEFAULT '[]'::jsonb,
 completed_at timestamptz NOT NULL DEFAULT now(), UNIQUE(campaign_id,user_id)
);
CREATE TABLE IF NOT EXISTS public.contests (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), title varchar(160) NOT NULL, description text,
 status text NOT NULL DEFAULT 'draft' CHECK (status IN ('draft','scheduled','active','closed','drawn','archived')),
 starts_at timestamptz, ends_at timestamptz, rules jsonb NOT NULL DEFAULT '{}'::jsonb,
 created_by uuid REFERENCES neon_auth."user"(id) ON DELETE SET NULL, created_at timestamptz NOT NULL DEFAULT now(),
 CHECK (ends_at IS NULL OR starts_at IS NULL OR ends_at > starts_at)
);
CREATE TABLE IF NOT EXISTS public.contest_entries (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), contest_id uuid NOT NULL REFERENCES public.contests(id) ON DELETE CASCADE,
 user_id uuid NOT NULL REFERENCES neon_auth."user"(id) ON DELETE CASCADE,
 entry_data jsonb NOT NULL DEFAULT '{}'::jsonb,
 status text NOT NULL DEFAULT 'valid' CHECK (status IN ('valid','disqualified','winner')),
 created_at timestamptz NOT NULL DEFAULT now(), UNIQUE(contest_id,user_id)
);
CREATE TABLE IF NOT EXISTS public.reward_tasks (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), code varchar(60) NOT NULL UNIQUE,
 title varchar(140) NOT NULL, description text, task_type text NOT NULL,
 target_value bigint NOT NULL DEFAULT 1 CHECK (target_value>0), reward_points bigint NOT NULL DEFAULT 0 CHECK (reward_points>=0),
 starts_at timestamptz, ends_at timestamptz, is_active boolean NOT NULL DEFAULT false,
 created_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE IF NOT EXISTS public.user_task_progress (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), task_id uuid NOT NULL REFERENCES public.reward_tasks(id) ON DELETE CASCADE,
 user_id uuid NOT NULL REFERENCES neon_auth."user"(id) ON DELETE CASCADE,
 progress_value bigint NOT NULL DEFAULT 0 CHECK (progress_value>=0), completed_at timestamptz,
 reward_transaction_id uuid REFERENCES public.ledger_transactions(id) ON DELETE RESTRICT,
 updated_at timestamptz NOT NULL DEFAULT now(), UNIQUE(task_id,user_id)
);
CREATE TABLE IF NOT EXISTS public.user_notifications (
 id bigserial PRIMARY KEY, user_id uuid NOT NULL REFERENCES neon_auth."user"(id) ON DELETE CASCADE,
 notification_type varchar(60) NOT NULL, title varchar(160) NOT NULL, body text,
 payload jsonb NOT NULL DEFAULT '{}'::jsonb, read_at timestamptz, created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS user_notifications_unread_idx ON public.user_notifications(user_id, created_at DESC) WHERE read_at IS NULL;
INSERT INTO public.live_rooms(code,title,description,status,admin_only_publish)
VALUES ('main','غرفة هلا وين','الغرفة الرسمية للمنصة. النشر الصوتي للإدارة فقط في مرحلة الإطلاق.','closed',true)
ON CONFLICT(code) DO NOTHING;
INSERT INTO public.gift_catalog(code,title,icon_key,token_cost,sort_order) VALUES
('rose','وردة','gift_rose',5,10),('heart','قلب','gift_heart',10,20),('star','نجمة','gift_star',25,30),('crown','تاج','gift_crown',100,40)
ON CONFLICT(code) DO NOTHING;
INSERT INTO public.radio_channels(code,title,description,is_active,sort_order)
VALUES ('main-radio','إذاعة هلا وين','القناة الإذاعية الرئيسية؛ يضاف رابط البث من لوحة الإدارة.',false,10)
ON CONFLICT(code) DO NOTHING;
