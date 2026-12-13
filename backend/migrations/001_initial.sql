CREATE TABLE users (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), display_name text NOT NULL CHECK(length(display_name) BETWEEN 1 AND 100),
 phone_e164 text NOT NULL UNIQUE CHECK(phone_e164 ~ '^\+91[6-9][0-9]{9}$'), password_hash text NOT NULL,
 status text NOT NULL DEFAULT 'active' CHECK(status IN ('active','suspended')), must_change_password boolean NOT NULL DEFAULT false,
 credential_version bigint NOT NULL DEFAULT 1 CHECK(credential_version>0), timezone text NOT NULL DEFAULT 'Asia/Kolkata' CHECK(timezone='Asia/Kolkata'),
 unit_system text NOT NULL DEFAULT 'metric' CHECK(unit_system='metric'), notification_enabled boolean NOT NULL DEFAULT true,
 created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE event_logs (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), user_id uuid REFERENCES users(id), actor_type text NOT NULL CHECK(actor_type IN ('user','admin','system')),
 actor_id text, event_type text NOT NULL, entity_type text NOT NULL, entity_id uuid, meta_data jsonb NOT NULL DEFAULT '{}'::jsonb CHECK(jsonb_typeof(meta_data)='object'),
 occurred_at timestamptz NOT NULL DEFAULT now(), request_id text
);
CREATE INDEX events_user_time ON event_logs(user_id,occurred_at DESC);
CREATE INDEX events_entity_time ON event_logs(entity_type,entity_id,occurred_at DESC);
CREATE INDEX events_request ON event_logs(request_id);
CREATE UNIQUE INDEX reset_request ON event_logs(actor_type,actor_id,event_type,request_id) WHERE event_type='user.password_reset';
CREATE FUNCTION immutable_event() RETURNS trigger LANGUAGE plpgsql AS $$BEGIN RAISE EXCEPTION 'audit records are append-only'; END$$;
CREATE TRIGGER event_immutable BEFORE UPDATE OR DELETE ON event_logs FOR EACH ROW EXECUTE FUNCTION immutable_event();
CREATE TABLE exercises (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), name text NOT NULL CHECK(length(name) BETWEEN 1 AND 150), instructions text NOT NULL,
 difficulty text NOT NULL CHECK(difficulty IN ('beginner','intermediate','advanced')), tracking_type text NOT NULL CHECK(tracking_type IN ('reps_load','reps_only','duration')),
 muscle_codes text[] NOT NULL DEFAULT '{}', equipment_codes text[] NOT NULL DEFAULT '{}', status text NOT NULL DEFAULT 'draft' CHECK(status IN ('draft','published','archived')),
 published_media_asset_id uuid, pending_media_asset_id uuid, first_used_at timestamptz, version bigint NOT NULL DEFAULT 1,
 created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE image_budget_periods (
 period_start date NOT NULL, currency text NOT NULL, limit_amount bigint NOT NULL CHECK(limit_amount>=0), reserved_amount bigint NOT NULL DEFAULT 0 CHECK(reserved_amount>=0),
 spent_amount bigint NOT NULL DEFAULT 0 CHECK(spent_amount>=0), PRIMARY KEY(period_start,currency), CHECK(reserved_amount+spent_amount<=limit_amount)
);
CREATE TABLE image_generations (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), admin_id text NOT NULL, exercise_id uuid NOT NULL REFERENCES exercises(id), source_exercise_version bigint NOT NULL,
 request_id uuid NOT NULL, payload_hash text NOT NULL, prompt text NOT NULL, style text NOT NULL DEFAULT '', provider text NOT NULL, model text NOT NULL,
 provider_request_id text, status text NOT NULL CHECK(status IN ('queued','running','succeeded','failed','unknown','discarded')),
 estimated_cost bigint NOT NULL CHECK(estimated_cost>=0), actual_cost bigint, currency text NOT NULL, budget_period date NOT NULL,
 created_at timestamptz NOT NULL DEFAULT now(), finished_at timestamptz, error_code text, UNIQUE(admin_id,request_id), UNIQUE(id,exercise_id),
 FOREIGN KEY(budget_period,currency) REFERENCES image_budget_periods(period_start,currency)
);
CREATE TABLE media_assets (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), exercise_id uuid NOT NULL REFERENCES exercises(id), storage_key text NOT NULL UNIQUE,
 mime_type text NOT NULL CHECK(mime_type IN ('image/png','image/jpeg','image/webp')), bytes bigint NOT NULL CHECK(bytes BETWEEN 1 AND 5242880), checksum text,
 source text NOT NULL CHECK(source IN ('upload','generated')), state text NOT NULL CHECK(state IN ('pending','candidate','approved','rejected')),
 generation_id uuid, created_at timestamptz NOT NULL DEFAULT now(), UNIQUE(id,exercise_id),
 FOREIGN KEY(generation_id,exercise_id) REFERENCES image_generations(id,exercise_id)
);
ALTER TABLE exercises ADD FOREIGN KEY(published_media_asset_id,id) REFERENCES media_assets(id,exercise_id);
ALTER TABLE exercises ADD FOREIGN KEY(pending_media_asset_id,id) REFERENCES media_assets(id,exercise_id);
CREATE TABLE jobs (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), type text NOT NULL CHECK(type IN ('image_generate','cleanup')), payload jsonb NOT NULL,
 dedupe_key text NOT NULL UNIQUE, status text NOT NULL DEFAULT 'queued' CHECK(status IN ('queued','running','succeeded','failed','unknown')),
 run_after timestamptz NOT NULL DEFAULT now(), attempts int NOT NULL DEFAULT 0, lease_until timestamptz, last_error text, created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX jobs_due ON jobs(status,run_after);
CREATE TABLE habits (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), user_id uuid NOT NULL REFERENCES users(id), name text NOT NULL CHECK(length(name) BETWEEN 1 AND 150),
 kind text NOT NULL CHECK(kind IN ('binary','count')), unit text NOT NULL, weekdays smallint[] NOT NULL,
 target_value numeric(12,3) NOT NULL CHECK(target_value>0), start_date date NOT NULL, archived_from_date date, version bigint NOT NULL DEFAULT 1,
 created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now(), UNIQUE(id,user_id),
 CHECK(cardinality(weekdays) BETWEEN 1 AND 7 AND weekdays <@ ARRAY[0,1,2,3,4,5,6]::smallint[]), CHECK(kind<>'binary' OR target_value=1),
 CHECK(archived_from_date IS NULL OR archived_from_date>=start_date)
);
CREATE INDEX habits_owner ON habits(user_id,id);
CREATE TABLE habit_logs (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), habit_id uuid NOT NULL, user_id uuid NOT NULL REFERENCES users(id), local_date date NOT NULL,
 value numeric(12,3) NOT NULL CHECK(value>=0), version bigint NOT NULL DEFAULT 1, recorded_at timestamptz NOT NULL DEFAULT now(),
 UNIQUE(habit_id,local_date), FOREIGN KEY(habit_id,user_id) REFERENCES habits(id,user_id)
);
CREATE INDEX habit_logs_owner_date ON habit_logs(user_id,local_date);
CREATE TABLE reminders (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), user_id uuid NOT NULL REFERENCES users(id), habit_id uuid NOT NULL UNIQUE,
 local_time time NOT NULL, enabled boolean NOT NULL DEFAULT true, version bigint NOT NULL DEFAULT 1,
 FOREIGN KEY(habit_id,user_id) REFERENCES habits(id,user_id)
);
CREATE TABLE workout_sessions (
 id uuid PRIMARY KEY, user_id uuid NOT NULL REFERENCES users(id), status text NOT NULL DEFAULT 'draft' CHECK(status IN ('draft','completed','discarded')),
 started_at timestamptz NOT NULL, finished_at timestamptz, local_date date, duration_seconds bigint, version bigint NOT NULL DEFAULT 1,
 created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now(), UNIQUE(id,user_id),
 CHECK(finished_at IS NULL OR finished_at>=started_at), CHECK(duration_seconds IS NULL OR duration_seconds>=0),
 CHECK(status<>'completed' OR (finished_at IS NOT NULL AND local_date IS NOT NULL AND duration_seconds IS NOT NULL))
);
CREATE INDEX workouts_owner_date ON workout_sessions(user_id,local_date);
CREATE TABLE workout_exercises (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), session_id uuid NOT NULL, user_id uuid NOT NULL REFERENCES users(id), exercise_id uuid NOT NULL REFERENCES exercises(id),
 name_snapshot text NOT NULL, tracking_type_snapshot text NOT NULL CHECK(tracking_type_snapshot IN ('reps_load','reps_only','duration')),
 sort_order int NOT NULL CHECK(sort_order>=0), UNIQUE(session_id,sort_order), UNIQUE(id,user_id),
 FOREIGN KEY(session_id,user_id) REFERENCES workout_sessions(id,user_id) ON DELETE CASCADE
);
CREATE INDEX workout_exercises_catalog ON workout_exercises(exercise_id);
CREATE TABLE workout_sets (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), workout_exercise_id uuid NOT NULL, user_id uuid NOT NULL REFERENCES users(id), set_number int NOT NULL CHECK(set_number>0),
 reps int CHECK(reps>0), load_kg numeric(10,3) CHECK(load_kg>=0), duration_seconds int CHECK(duration_seconds>0),
 UNIQUE(workout_exercise_id,set_number), FOREIGN KEY(workout_exercise_id,user_id) REFERENCES workout_exercises(id,user_id) ON DELETE CASCADE,
 CHECK((reps IS NOT NULL AND duration_seconds IS NULL) OR (reps IS NULL AND load_kg IS NULL AND duration_seconds IS NOT NULL))
);
CREATE TABLE tracked_exercises (
 user_id uuid NOT NULL REFERENCES users(id), exercise_id uuid NOT NULL REFERENCES exercises(id), selected_at timestamptz NOT NULL DEFAULT now(), PRIMARY KEY(user_id,exercise_id)
);
CREATE TABLE measurements (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), user_id uuid NOT NULL REFERENCES users(id), metric text NOT NULL CHECK(metric='weight_kg'), local_date date NOT NULL,
 value numeric(8,3) NOT NULL CHECK(value>0 AND value<=1000), version bigint NOT NULL DEFAULT 1, UNIQUE(user_id,metric,local_date)
);
CREATE TABLE summary_snapshots (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), user_id uuid NOT NULL REFERENCES users(id), request_id uuid NOT NULL, week_start date NOT NULL, period_end_exclusive date NOT NULL,
 timezone text NOT NULL DEFAULT 'Asia/Kolkata' CHECK(timezone='Asia/Kolkata'), generated_at timestamptz NOT NULL, source_as_of timestamptz NOT NULL,
 saved_at timestamptz, expires_at timestamptz, status text NOT NULL CHECK(status IN ('preview','saved','expired')), calculation_version int NOT NULL DEFAULT 1,
 payload_json jsonb, UNIQUE(user_id,request_id), CHECK(extract(isodow FROM week_start)=1), CHECK(period_end_exclusive=week_start+7),
 CHECK(status<>'saved' OR (saved_at IS NOT NULL AND expires_at IS NULL AND payload_json IS NOT NULL))
);
CREATE INDEX summaries_owner ON summary_snapshots(user_id,generated_at DESC,id);
CREATE FUNCTION immutable_summary() RETURNS trigger LANGUAGE plpgsql AS $$BEGIN
 IF OLD.status='saved' AND NEW IS DISTINCT FROM OLD THEN RAISE EXCEPTION 'saved summaries are immutable'; END IF;
 IF OLD.status='preview' AND NEW.status<>'expired' AND NEW.payload_json IS DISTINCT FROM OLD.payload_json THEN RAISE EXCEPTION 'preview payload is immutable'; END IF;
 RETURN NEW; END$$;
CREATE TRIGGER summary_immutable BEFORE UPDATE ON summary_snapshots FOR EACH ROW EXECUTE FUNCTION immutable_summary();
CREATE TABLE peer_invites (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), inviter_id uuid NOT NULL REFERENCES users(id), token_hash text NOT NULL UNIQUE,
 expires_at timestamptz NOT NULL, redeemed_by uuid REFERENCES users(id), redeemed_at timestamptz, revoked_at timestamptz,
 CHECK(redeemed_by IS NULL OR redeemed_by<>inviter_id)
);
CREATE TABLE peer_connections (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), user_a_id uuid NOT NULL REFERENCES users(id), user_b_id uuid NOT NULL REFERENCES users(id),
 requested_by uuid NOT NULL REFERENCES users(id), status text NOT NULL CHECK(status IN ('pending','accepted','rejected','removed')), accepted_at timestamptz,
 UNIQUE(user_a_id,user_b_id), CHECK(user_a_id<user_b_id), CHECK(requested_by IN (user_a_id,user_b_id))
);
CREATE TABLE peer_sharing (
 connection_id uuid NOT NULL REFERENCES peer_connections(id) ON DELETE CASCADE, owner_id uuid NOT NULL REFERENCES users(id),
 share_habit_rate boolean NOT NULL DEFAULT false, share_workout_count boolean NOT NULL DEFAULT false, share_active_days boolean NOT NULL DEFAULT false,
 PRIMARY KEY(connection_id,owner_id)
);
CREATE TABLE user_blocks (
 blocker_id uuid NOT NULL REFERENCES users(id), blocked_id uuid NOT NULL REFERENCES users(id), PRIMARY KEY(blocker_id,blocked_id), CHECK(blocker_id<>blocked_id)
);
CREATE TABLE abuse_reports (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), reporter_id uuid NOT NULL REFERENCES users(id), reported_user_id uuid NOT NULL REFERENCES users(id),
 reason_code text NOT NULL CHECK(length(reason_code) BETWEEN 1 AND 50), details text NOT NULL CHECK(length(details)<=2000), status text NOT NULL DEFAULT 'open' CHECK(status IN ('open','resolved','dismissed')),
 resolved_by_admin_id text, resolved_at timestamptz, created_at timestamptz NOT NULL DEFAULT now(), CHECK(reporter_id<>reported_user_id)
);
