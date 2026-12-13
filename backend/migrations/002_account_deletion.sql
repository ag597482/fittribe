-- Erasure is the sole exception to audit append-only behavior. Scope it to a
-- nested users DELETE trigger and the account's records; never disable triggers.
CREATE FUNCTION account_event_matches(event event_logs, account_id uuid, entity_ids uuid[])
RETURNS boolean LANGUAGE sql IMMUTABLE AS $$
 SELECT COALESCE(event.user_id = account_id, false)
     OR (event.actor_type = 'user' AND COALESCE(event.actor_id = account_id::text, false))
     OR COALESCE(event.entity_id = ANY(entity_ids), false)
     OR jsonb_path_exists(event.meta_data, '$.** ? (@ == $user_id)', jsonb_build_object('user_id', account_id::text));
$$;

CREATE OR REPLACE FUNCTION immutable_event() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
 account_id uuid := NULLIF(current_setting('in_health.erasing_user', true), '')::uuid;
 entity_ids uuid[] := COALESCE(NULLIF(current_setting('in_health.erasing_entities', true), '')::uuid[], '{}');
BEGIN
 IF TG_OP = 'DELETE' AND pg_trigger_depth() = 2 AND account_id IS NOT NULL
    AND account_event_matches(OLD, account_id, entity_ids) THEN
   RETURN OLD;
 END IF;
 RAISE EXCEPTION 'audit records are append-only';
END;
$$;

CREATE FUNCTION erase_account_data() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
 entity_ids uuid[];
BEGIN
 -- The user DELETE holds a row lock. FK checks for new personal records wait
 -- for it and fail after commit; API writes also lock/revalidate this user.
 SELECT array_agg(id) INTO entity_ids FROM (
   SELECT OLD.id AS id
   UNION ALL SELECT id FROM habits WHERE user_id = OLD.id
   UNION ALL SELECT id FROM habit_logs WHERE user_id = OLD.id
   UNION ALL SELECT id FROM reminders WHERE user_id = OLD.id
   UNION ALL SELECT id FROM workout_sessions WHERE user_id = OLD.id
   UNION ALL SELECT id FROM workout_exercises WHERE user_id = OLD.id
   UNION ALL SELECT id FROM workout_sets WHERE user_id = OLD.id
   UNION ALL SELECT id FROM measurements WHERE user_id = OLD.id
   UNION ALL SELECT id FROM summary_snapshots WHERE user_id = OLD.id
   UNION ALL SELECT id FROM peer_invites WHERE inviter_id = OLD.id OR redeemed_by = OLD.id
   UNION ALL SELECT id FROM peer_connections WHERE user_a_id = OLD.id OR user_b_id = OLD.id
   UNION ALL SELECT id FROM abuse_reports WHERE reporter_id = OLD.id OR reported_user_id = OLD.id
 ) owned;

 DELETE FROM reminders WHERE user_id = OLD.id;
 DELETE FROM habit_logs WHERE user_id = OLD.id;
 DELETE FROM habits WHERE user_id = OLD.id;
 DELETE FROM workout_sessions WHERE user_id = OLD.id; -- cascades exercises/sets
 DELETE FROM tracked_exercises WHERE user_id = OLD.id;
 DELETE FROM measurements WHERE user_id = OLD.id;
 DELETE FROM summary_snapshots WHERE user_id = OLD.id;
 DELETE FROM peer_sharing WHERE owner_id = OLD.id;
 DELETE FROM peer_connections WHERE user_a_id = OLD.id OR user_b_id = OLD.id; -- cascades sharing
 DELETE FROM peer_invites WHERE inviter_id = OLD.id OR redeemed_by = OLD.id;
 DELETE FROM user_blocks WHERE blocker_id = OLD.id OR blocked_id = OLD.id;
 DELETE FROM abuse_reports WHERE reporter_id = OLD.id OR reported_user_id = OLD.id;

 -- Sweep audits after dependent DELETEs finish waiting for concurrent writers.
 -- Those writers' committed events are now visible to this statement.
 PERFORM set_config('in_health.erasing_user', OLD.id::text, true);
 PERFORM set_config('in_health.erasing_entities', entity_ids::text, true);
 DELETE FROM event_logs WHERE account_event_matches(event_logs, OLD.id, entity_ids);
 PERFORM set_config('in_health.erasing_user', '', true);
 PERFORM set_config('in_health.erasing_entities', '', true);
 RETURN OLD;
END;
$$;
CREATE TRIGGER user_erase_data BEFORE DELETE ON users FOR EACH ROW EXECUTE FUNCTION erase_account_data();
