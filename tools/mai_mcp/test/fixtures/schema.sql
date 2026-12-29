-- schemaVersion 20
---
CREATE TABLE "app_settings" ("id" INTEGER NOT NULL DEFAULT 1, "morning_reminder_enabled" INTEGER NOT NULL DEFAULT 1 CHECK ("morning_reminder_enabled" IN (0, 1)), "evening_reminder_enabled" INTEGER NOT NULL DEFAULT 1 CHECK ("evening_reminder_enabled" IN (0, 1)), "morning_hour" INTEGER NOT NULL DEFAULT 8, "morning_minute" INTEGER NOT NULL DEFAULT 0, "evening_hour" INTEGER NOT NULL DEFAULT 20, "evening_minute" INTEGER NOT NULL DEFAULT 0, "calendar_sync_enabled" INTEGER NOT NULL DEFAULT 0 CHECK ("calendar_sync_enabled" IN (0, 1)), "calendar_id" TEXT NULL, "calendar_include_title" INTEGER NOT NULL DEFAULT 0 CHECK ("calendar_include_title" IN (0, 1)), "app_lock_enabled" INTEGER NOT NULL DEFAULT 0 CHECK ("app_lock_enabled" IN (0, 1)), "onboarding_completed" INTEGER NOT NULL DEFAULT 0 CHECK ("onboarding_completed" IN (0, 1)), "appointment_reminders_enabled" INTEGER NOT NULL DEFAULT 1 CHECK ("appointment_reminders_enabled" IN (0, 1)), "appointment_reminder_leads" TEXT NOT NULL DEFAULT '1440,60', "notification_topics" TEXT NOT NULL DEFAULT '', "cycle_tracking" INTEGER NOT NULL DEFAULT 0 CHECK ("cycle_tracking" IN (0, 1)), "menopause_tracking" INTEGER NOT NULL DEFAULT 0 CHECK ("menopause_tracking" IN (0, 1)), "pregnancy_tracking" INTEGER NOT NULL DEFAULT 0 CHECK ("pregnancy_tracking" IN (0, 1)), "show_fertile_window" INTEGER NOT NULL DEFAULT 0 CHECK ("show_fertile_window" IN (0, 1)), "temperature_unit" TEXT NULL, "glucose_unit" TEXT NULL, "weight_unit" TEXT NULL, "psych_questionnaires" INTEGER NOT NULL DEFAULT 0 CHECK ("psych_questionnaires" IN (0, 1)), "typical_cycle_length" INTEGER NULL, "cycle_setup_done" INTEGER NOT NULL DEFAULT 0 CHECK ("cycle_setup_done" IN (0, 1)), "calendar_first_weekday" INTEGER NULL, "widget_discreet" INTEGER NULL CHECK ("widget_discreet" IN (0, 1)), PRIMARY KEY ("id"));
---
CREATE TABLE "appointment_diagnoses" ("appointment_id" TEXT NOT NULL REFERENCES appointments (id), "diagnosis_id" TEXT NOT NULL REFERENCES diagnoses (id), PRIMARY KEY ("appointment_id", "diagnosis_id"));
---
CREATE TABLE "appointment_symptoms" ("appointment_id" TEXT NOT NULL REFERENCES appointments (id), "symptom_id" TEXT NOT NULL REFERENCES symptoms (id), PRIMARY KEY ("appointment_id", "symptom_id"));
---
CREATE TABLE "appointments" ("archived_at" INTEGER NULL, "id" TEXT NOT NULL, "doctor_id" TEXT NOT NULL REFERENCES doctors (id), "scheduled_at" INTEGER NOT NULL, "duration_min" INTEGER NULL, "title" TEXT NULL, "notes" TEXT NULL, "status" INTEGER NOT NULL, "created_at" INTEGER NOT NULL, "updated_at" INTEGER NOT NULL, PRIMARY KEY ("id"));
---
CREATE TABLE "calendar_links" ("appointment_id" TEXT NOT NULL, "calendar_id" TEXT NOT NULL, "external_event_id" TEXT NULL, "payload_hash" TEXT NULL, "synced_at" INTEGER NULL, "last_error" TEXT NULL, PRIMARY KEY ("appointment_id"));
---
CREATE TABLE "cycle_days" ("day" TEXT NOT NULL, "flow" INTEGER NULL, "pbac_json" TEXT NULL, "pain" INTEGER NULL, "pain_locations" TEXT NULL, "symptoms" TEXT NULL, "discharge" TEXT NULL, "painkiller" INTEGER NULL CHECK ("painkiller" IN (0, 1)), "painkiller_name" TEXT NULL, "painkiller_helped" INTEGER NULL CHECK ("painkiller_helped" IN (0, 1)), "hot_flashes" INTEGER NULL, "hot_flash_intensity" INTEGER NULL, "night_sweats" INTEGER NULL, "fetal_movement" INTEGER NULL, "weight_kg" REAL NULL, "bp_systolic" INTEGER NULL, "bp_diastolic" INTEGER NULL, "note" TEXT NULL, "updated_at" INTEGER NOT NULL, PRIMARY KEY ("day"));
---
CREATE TABLE device_meta (key TEXT NOT NULL PRIMARY KEY, value TEXT NOT NULL);
---
CREATE TABLE "diagnoses" ("archived_at" INTEGER NULL, "id" TEXT NOT NULL, "title" TEXT NOT NULL, "notes" TEXT NULL, "started_at" INTEGER NULL, "ended_at" INTEGER NULL, "status" INTEGER NOT NULL, "created_at" INTEGER NOT NULL, "updated_at" INTEGER NOT NULL, PRIMARY KEY ("id"));
---
CREATE TABLE "doctor_symptoms" ("doctor_id" TEXT NOT NULL REFERENCES doctors (id), "symptom_id" TEXT NOT NULL REFERENCES symptoms (id), PRIMARY KEY ("doctor_id", "symptom_id"));
---
CREATE TABLE "doctors" ("archived_at" INTEGER NULL, "id" TEXT NOT NULL, "name" TEXT NOT NULL, "specialty" TEXT NULL, "practice_name" TEXT NULL, "phone" TEXT NULL, "address" TEXT NULL, "notes" TEXT NULL, "created_at" INTEGER NOT NULL, "updated_at" INTEGER NOT NULL, PRIMARY KEY ("id"));
---
CREATE TABLE fts_src (entity_type TEXT NOT NULL, entity_id TEXT NOT NULL, title TEXT NOT NULL, body TEXT NOT NULL, PRIMARY KEY (entity_type, entity_id));
---
CREATE TABLE hub_apply (flag INTEGER NOT NULL);
---
CREATE TABLE hub_blobs (space_id TEXT NOT NULL, collection TEXT NOT NULL, key TEXT NOT NULL, blob_id TEXT NOT NULL, blob_key TEXT NOT NULL, local_path TEXT NOT NULL, ext TEXT NOT NULL, PRIMARY KEY (space_id, collection, key));
---
CREATE TABLE hub_outbox (collection TEXT NOT NULL, key TEXT NOT NULL, ts INTEGER NOT NULL, hlc INTEGER, PRIMARY KEY (collection, key));
---
CREATE TABLE hub_rows (space_id TEXT NOT NULL, collection TEXT NOT NULL, key TEXT NOT NULL, hlc INTEGER NOT NULL, node TEXT NOT NULL, rev INTEGER NOT NULL, PRIMARY KEY (space_id, collection, key));
---
CREATE TABLE hub_state (space_id TEXT NOT NULL PRIMARY KEY, cursor INTEGER NOT NULL);
---
CREATE TABLE "medication_intakes" ("id" TEXT NOT NULL, "medication_id" TEXT NOT NULL REFERENCES medications (id), "scheduled_for" INTEGER NULL, "recorded_at" INTEGER NOT NULL, "status" INTEGER NOT NULL, "dose_amount" REAL NULL, "note" TEXT NULL, PRIMARY KEY ("id"));
---
CREATE TABLE "medication_schedules" ("id" TEXT NOT NULL, "medication_id" TEXT NOT NULL REFERENCES medications (id), "slot" INTEGER NOT NULL UNIQUE, "hour" INTEGER NOT NULL, "minute" INTEGER NOT NULL, "weekdays" INTEGER NOT NULL DEFAULT 127, "dose_amount" REAL NULL, PRIMARY KEY ("id"));
---
CREATE TABLE "medications" ("archived_at" INTEGER NULL, "id" TEXT NOT NULL, "name" TEXT NOT NULL, "dosage" TEXT NULL, "schedule_text" TEXT NULL, "diagnosis_id" TEXT NULL REFERENCES diagnoses (id), "started_at" INTEGER NULL, "ended_at" INTEGER NULL, "notes" TEXT NULL, "created_at" INTEGER NOT NULL, "form" INTEGER NULL, "dose_amount" REAL NULL, "dose_unit" TEXT NULL, "instructions" TEXT NULL, "prescriber_id" TEXT NULL REFERENCES doctors (id), "pharmacy_id" TEXT NULL REFERENCES pharmacies (id), "reminders_enabled" INTEGER NOT NULL DEFAULT 1 CHECK ("reminders_enabled" IN (0, 1)), PRIMARY KEY ("id"));
---
CREATE TABLE "mrs_assessments" ("id" TEXT NOT NULL, "recorded_at" INTEGER NOT NULL, "scores" TEXT NOT NULL, "note" TEXT NULL, PRIMARY KEY ("id"));
---
CREATE TABLE "notes" ("archived_at" INTEGER NULL, "id" TEXT NOT NULL, "body" TEXT NOT NULL, "related_appointment_id" TEXT NULL REFERENCES appointments (id), "related_diagnosis_id" TEXT NULL REFERENCES diagnoses (id), "created_at" INTEGER NOT NULL, "updated_at" INTEGER NOT NULL, PRIMARY KEY ("id"));
---
CREATE TABLE "pharmacies" ("archived_at" INTEGER NULL, "id" TEXT NOT NULL, "name" TEXT NOT NULL, "address" TEXT NULL, "phone" TEXT NULL, "notes" TEXT NULL, "created_at" INTEGER NOT NULL, "updated_at" INTEGER NOT NULL, PRIMARY KEY ("id"));
---
CREATE TABLE "pregnancies" ("id" TEXT NOT NULL, "lmp" TEXT NULL, "due_date" TEXT NULL, "created_at" INTEGER NOT NULL, "ended_at" INTEGER NULL, "outcome" TEXT NULL, "note" TEXT NULL, PRIMARY KEY ("id"));
---
CREATE TABLE "profiles" ("id" TEXT NOT NULL, "name" TEXT NOT NULL, "short" TEXT NULL, "color" TEXT NULL, "kind" TEXT NOT NULL DEFAULT 'adult', "birth_year" INTEGER NULL, "user_id" TEXT NULL, "managed_by" TEXT NOT NULL DEFAULT '[]', "is_self" INTEGER NOT NULL DEFAULT 0 CHECK ("is_self" IN (0, 1)), "hub_space_id" TEXT NULL, "deleted" INTEGER NOT NULL DEFAULT 0 CHECK ("deleted" IN (0, 1)), "created_at" INTEGER NOT NULL, "updated_at" INTEGER NOT NULL, PRIMARY KEY ("id"));
---
CREATE TABLE "psych_assessments" ("id" TEXT NOT NULL, "recorded_at" INTEGER NOT NULL, "instrument" TEXT NOT NULL, "scores" TEXT NOT NULL, "note" TEXT NULL, PRIMARY KEY ("id"));
---
CREATE TABLE record_vectors (
      entity_type TEXT NOT NULL,
      entity_id TEXT NOT NULL,
      chunk INTEGER NOT NULL,
      model TEXT NOT NULL,
      source_hash TEXT NOT NULL,
      content TEXT NOT NULL,
      vector BLOB NOT NULL,
      PRIMARY KEY (entity_type, entity_id, chunk)
    );
---
CREATE VIRTUAL TABLE records_fts USING fts5(
          entity_type,
          entity_id,
          title,
          body,
          tokenize = 'unicode61'
        );
---
CREATE TABLE "reminder_symptoms" ("reminder_id" TEXT NOT NULL REFERENCES reminders (id), "symptom_id" TEXT NOT NULL REFERENCES symptoms (id), PRIMARY KEY ("reminder_id", "symptom_id"));
---
CREATE TABLE "reminders" ("id" TEXT NOT NULL, "slot" INTEGER NOT NULL UNIQUE, "title" TEXT NOT NULL, "body" TEXT NULL, "hour" INTEGER NOT NULL, "minute" INTEGER NOT NULL, "weekdays" INTEGER NOT NULL DEFAULT 127, "enabled" INTEGER NOT NULL DEFAULT 1 CHECK ("enabled" IN (0, 1)), "created_at" INTEGER NOT NULL, "updated_at" INTEGER NOT NULL, PRIMARY KEY ("id"));
---
CREATE TABLE "reports" ("archived_at" INTEGER NULL, "id" TEXT NOT NULL, "appointment_id" TEXT NULL REFERENCES appointments (id), "title" TEXT NOT NULL, "mime_type" TEXT NOT NULL, "local_path" TEXT NOT NULL, "extracted_text" TEXT NULL, "page_count" INTEGER NULL, "source" INTEGER NOT NULL, "created_at" INTEGER NOT NULL, PRIMARY KEY ("id"));
---
CREATE TABLE "symptom_media" ("id" TEXT NOT NULL, "symptom_id" TEXT NOT NULL REFERENCES symptoms (id), "observation_id" TEXT NULL REFERENCES symptom_observations (id), "kind" INTEGER NOT NULL, "mime_type" TEXT NOT NULL, "local_path" TEXT NOT NULL, "duration_ms" INTEGER NULL, "note" TEXT NULL, "recorded_at" INTEGER NOT NULL, PRIMARY KEY ("id"));
---
CREATE TABLE "symptom_observations" ("id" TEXT NOT NULL, "symptom_id" TEXT NOT NULL REFERENCES symptoms (id), "recorded_at" INTEGER NOT NULL, "kind" INTEGER NOT NULL, "value_number" REAL NULL, "value_text" TEXT NULL, "value_color" TEXT NULL, "unit" TEXT NULL, "note" TEXT NULL, "sensation" TEXT NULL, "quality" TEXT NULL, "location" TEXT NULL, "side" TEXT NULL, "pattern" TEXT NULL, "measure" TEXT NULL, "value_number2" REAL NULL, "measure2" TEXT NULL, "secondary_value" REAL NULL, "energy" INTEGER NULL, "sleep_hours" REAL NULL, "anxiety" INTEGER NULL, "journal" TEXT NULL, PRIMARY KEY ("id"));
---
CREATE TABLE "symptoms" ("archived_at" INTEGER NULL, "id" TEXT NOT NULL, "label" TEXT NOT NULL, "diagnosis_id" TEXT NULL REFERENCES diagnoses (id), "body_region" TEXT NULL, "healed_at" INTEGER NULL, "check_in_cadence" INTEGER NOT NULL, "reminder_times_json" TEXT NOT NULL DEFAULT '[]', "created_at" INTEGER NOT NULL, "updated_at" INTEGER NOT NULL, "sensation" TEXT NULL, "quality" TEXT NULL, "side" TEXT NULL, "measure" TEXT NULL, "measure2" TEXT NULL, PRIMARY KEY ("id"));
---
CREATE TABLE "vaccinations" ("archived_at" INTEGER NULL, "id" TEXT NOT NULL, "vaccine" TEXT NOT NULL, "product" TEXT NULL, "administered_at" INTEGER NOT NULL, "dose_number" INTEGER NULL, "batch" TEXT NULL, "doctor_id" TEXT NULL REFERENCES doctors (id), "next_due_at" INTEGER NULL, "notes" TEXT NULL, "created_at" INTEGER NOT NULL, "updated_at" INTEGER NOT NULL, PRIMARY KEY ("id"));
---
CREATE TRIGGER hub_delete_appointment_diagnoses AFTER DELETE ON "appointment_diagnoses" WHEN NOT EXISTS (SELECT 1 FROM hub_apply) BEGIN INSERT INTO hub_outbox (collection, key, ts, hlc) VALUES ('appointment_diagnoses', json_array(OLD."appointment_id", OLD."diagnosis_id"), CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER), NULL) ON CONFLICT (collection, key) DO UPDATE SET ts = excluded.ts, hlc = NULL; END;
---
CREATE TRIGGER hub_delete_appointment_symptoms AFTER DELETE ON "appointment_symptoms" WHEN NOT EXISTS (SELECT 1 FROM hub_apply) BEGIN INSERT INTO hub_outbox (collection, key, ts, hlc) VALUES ('appointment_symptoms', json_array(OLD."appointment_id", OLD."symptom_id"), CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER), NULL) ON CONFLICT (collection, key) DO UPDATE SET ts = excluded.ts, hlc = NULL; END;
---
CREATE TRIGGER hub_delete_appointments AFTER DELETE ON "appointments" WHEN NOT EXISTS (SELECT 1 FROM hub_apply) BEGIN INSERT INTO hub_outbox (collection, key, ts, hlc) VALUES ('appointments', CAST(OLD."id" AS TEXT), CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER), NULL) ON CONFLICT (collection, key) DO UPDATE SET ts = excluded.ts, hlc = NULL; END;
---
CREATE TRIGGER hub_delete_cycle_days AFTER DELETE ON "cycle_days" WHEN NOT EXISTS (SELECT 1 FROM hub_apply) BEGIN INSERT INTO hub_outbox (collection, key, ts, hlc) VALUES ('cycle_days', CAST(OLD."day" AS TEXT), CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER), NULL) ON CONFLICT (collection, key) DO UPDATE SET ts = excluded.ts, hlc = NULL; END;
---
CREATE TRIGGER hub_delete_diagnoses AFTER DELETE ON "diagnoses" WHEN NOT EXISTS (SELECT 1 FROM hub_apply) BEGIN INSERT INTO hub_outbox (collection, key, ts, hlc) VALUES ('diagnoses', CAST(OLD."id" AS TEXT), CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER), NULL) ON CONFLICT (collection, key) DO UPDATE SET ts = excluded.ts, hlc = NULL; END;
---
CREATE TRIGGER hub_delete_doctor_symptoms AFTER DELETE ON "doctor_symptoms" WHEN NOT EXISTS (SELECT 1 FROM hub_apply) BEGIN INSERT INTO hub_outbox (collection, key, ts, hlc) VALUES ('doctor_symptoms', json_array(OLD."doctor_id", OLD."symptom_id"), CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER), NULL) ON CONFLICT (collection, key) DO UPDATE SET ts = excluded.ts, hlc = NULL; END;
---
CREATE TRIGGER hub_delete_doctors AFTER DELETE ON "doctors" WHEN NOT EXISTS (SELECT 1 FROM hub_apply) BEGIN INSERT INTO hub_outbox (collection, key, ts, hlc) VALUES ('doctors', CAST(OLD."id" AS TEXT), CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER), NULL) ON CONFLICT (collection, key) DO UPDATE SET ts = excluded.ts, hlc = NULL; END;
---
CREATE TRIGGER hub_delete_fts_src AFTER DELETE ON "fts_src" WHEN NOT EXISTS (SELECT 1 FROM hub_apply) BEGIN INSERT INTO hub_outbox (collection, key, ts, hlc) VALUES ('fts_src', json_array(OLD."entity_type", OLD."entity_id"), CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER), NULL) ON CONFLICT (collection, key) DO UPDATE SET ts = excluded.ts, hlc = NULL; END;
---
CREATE TRIGGER hub_delete_medication_intakes AFTER DELETE ON "medication_intakes" WHEN NOT EXISTS (SELECT 1 FROM hub_apply) BEGIN INSERT INTO hub_outbox (collection, key, ts, hlc) VALUES ('medication_intakes', CAST(OLD."id" AS TEXT), CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER), NULL) ON CONFLICT (collection, key) DO UPDATE SET ts = excluded.ts, hlc = NULL; END;
---
CREATE TRIGGER hub_delete_medication_schedules AFTER DELETE ON "medication_schedules" WHEN NOT EXISTS (SELECT 1 FROM hub_apply) BEGIN INSERT INTO hub_outbox (collection, key, ts, hlc) VALUES ('medication_schedules', CAST(OLD."id" AS TEXT), CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER), NULL) ON CONFLICT (collection, key) DO UPDATE SET ts = excluded.ts, hlc = NULL; END;
---
CREATE TRIGGER hub_delete_medications AFTER DELETE ON "medications" WHEN NOT EXISTS (SELECT 1 FROM hub_apply) BEGIN INSERT INTO hub_outbox (collection, key, ts, hlc) VALUES ('medications', CAST(OLD."id" AS TEXT), CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER), NULL) ON CONFLICT (collection, key) DO UPDATE SET ts = excluded.ts, hlc = NULL; END;
---
CREATE TRIGGER hub_delete_mrs_assessments AFTER DELETE ON "mrs_assessments" WHEN NOT EXISTS (SELECT 1 FROM hub_apply) BEGIN INSERT INTO hub_outbox (collection, key, ts, hlc) VALUES ('mrs_assessments', CAST(OLD."id" AS TEXT), CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER), NULL) ON CONFLICT (collection, key) DO UPDATE SET ts = excluded.ts, hlc = NULL; END;
---
CREATE TRIGGER hub_delete_notes AFTER DELETE ON "notes" WHEN NOT EXISTS (SELECT 1 FROM hub_apply) BEGIN INSERT INTO hub_outbox (collection, key, ts, hlc) VALUES ('notes', CAST(OLD."id" AS TEXT), CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER), NULL) ON CONFLICT (collection, key) DO UPDATE SET ts = excluded.ts, hlc = NULL; END;
---
CREATE TRIGGER hub_delete_pharmacies AFTER DELETE ON "pharmacies" WHEN NOT EXISTS (SELECT 1 FROM hub_apply) BEGIN INSERT INTO hub_outbox (collection, key, ts, hlc) VALUES ('pharmacies', CAST(OLD."id" AS TEXT), CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER), NULL) ON CONFLICT (collection, key) DO UPDATE SET ts = excluded.ts, hlc = NULL; END;
---
CREATE TRIGGER hub_delete_pregnancies AFTER DELETE ON "pregnancies" WHEN NOT EXISTS (SELECT 1 FROM hub_apply) BEGIN INSERT INTO hub_outbox (collection, key, ts, hlc) VALUES ('pregnancies', CAST(OLD."id" AS TEXT), CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER), NULL) ON CONFLICT (collection, key) DO UPDATE SET ts = excluded.ts, hlc = NULL; END;
---
CREATE TRIGGER hub_delete_profiles AFTER DELETE ON "profiles" WHEN NOT EXISTS (SELECT 1 FROM hub_apply) BEGIN INSERT INTO hub_outbox (collection, key, ts, hlc) VALUES ('profile', CAST(OLD."id" AS TEXT), CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER), NULL) ON CONFLICT (collection, key) DO UPDATE SET ts = excluded.ts, hlc = NULL; END;
---
CREATE TRIGGER hub_delete_psych_assessments AFTER DELETE ON "psych_assessments" WHEN NOT EXISTS (SELECT 1 FROM hub_apply) BEGIN INSERT INTO hub_outbox (collection, key, ts, hlc) VALUES ('psych_assessments', CAST(OLD."id" AS TEXT), CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER), NULL) ON CONFLICT (collection, key) DO UPDATE SET ts = excluded.ts, hlc = NULL; END;
---
CREATE TRIGGER hub_delete_reminder_symptoms AFTER DELETE ON "reminder_symptoms" WHEN NOT EXISTS (SELECT 1 FROM hub_apply) BEGIN INSERT INTO hub_outbox (collection, key, ts, hlc) VALUES ('reminder_symptoms', json_array(OLD."reminder_id", OLD."symptom_id"), CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER), NULL) ON CONFLICT (collection, key) DO UPDATE SET ts = excluded.ts, hlc = NULL; END;
---
CREATE TRIGGER hub_delete_reminders AFTER DELETE ON "reminders" WHEN NOT EXISTS (SELECT 1 FROM hub_apply) BEGIN INSERT INTO hub_outbox (collection, key, ts, hlc) VALUES ('reminders', CAST(OLD."id" AS TEXT), CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER), NULL) ON CONFLICT (collection, key) DO UPDATE SET ts = excluded.ts, hlc = NULL; END;
---
CREATE TRIGGER hub_delete_reports AFTER DELETE ON "reports" WHEN NOT EXISTS (SELECT 1 FROM hub_apply) BEGIN INSERT INTO hub_outbox (collection, key, ts, hlc) VALUES ('reports', CAST(OLD."id" AS TEXT), CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER), NULL) ON CONFLICT (collection, key) DO UPDATE SET ts = excluded.ts, hlc = NULL; END;
---
CREATE TRIGGER hub_delete_symptom_media AFTER DELETE ON "symptom_media" WHEN NOT EXISTS (SELECT 1 FROM hub_apply) BEGIN INSERT INTO hub_outbox (collection, key, ts, hlc) VALUES ('symptom_media', CAST(OLD."id" AS TEXT), CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER), NULL) ON CONFLICT (collection, key) DO UPDATE SET ts = excluded.ts, hlc = NULL; END;
---
CREATE TRIGGER hub_delete_symptom_observations AFTER DELETE ON "symptom_observations" WHEN NOT EXISTS (SELECT 1 FROM hub_apply) BEGIN INSERT INTO hub_outbox (collection, key, ts, hlc) VALUES ('symptom_observations', CAST(OLD."id" AS TEXT), CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER), NULL) ON CONFLICT (collection, key) DO UPDATE SET ts = excluded.ts, hlc = NULL; END;
---
CREATE TRIGGER hub_delete_symptoms AFTER DELETE ON "symptoms" WHEN NOT EXISTS (SELECT 1 FROM hub_apply) BEGIN INSERT INTO hub_outbox (collection, key, ts, hlc) VALUES ('symptoms', CAST(OLD."id" AS TEXT), CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER), NULL) ON CONFLICT (collection, key) DO UPDATE SET ts = excluded.ts, hlc = NULL; END;
---
CREATE TRIGGER hub_delete_vaccinations AFTER DELETE ON "vaccinations" WHEN NOT EXISTS (SELECT 1 FROM hub_apply) BEGIN INSERT INTO hub_outbox (collection, key, ts, hlc) VALUES ('vaccinations', CAST(OLD."id" AS TEXT), CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER), NULL) ON CONFLICT (collection, key) DO UPDATE SET ts = excluded.ts, hlc = NULL; END;
---
CREATE TRIGGER hub_insert_appointment_diagnoses AFTER INSERT ON "appointment_diagnoses" WHEN NOT EXISTS (SELECT 1 FROM hub_apply) BEGIN INSERT INTO hub_outbox (collection, key, ts, hlc) VALUES ('appointment_diagnoses', json_array(NEW."appointment_id", NEW."diagnosis_id"), CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER), NULL) ON CONFLICT (collection, key) DO UPDATE SET ts = excluded.ts, hlc = NULL; END;
---
CREATE TRIGGER hub_insert_appointment_symptoms AFTER INSERT ON "appointment_symptoms" WHEN NOT EXISTS (SELECT 1 FROM hub_apply) BEGIN INSERT INTO hub_outbox (collection, key, ts, hlc) VALUES ('appointment_symptoms', json_array(NEW."appointment_id", NEW."symptom_id"), CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER), NULL) ON CONFLICT (collection, key) DO UPDATE SET ts = excluded.ts, hlc = NULL; END;
---
CREATE TRIGGER hub_insert_appointments AFTER INSERT ON "appointments" WHEN NOT EXISTS (SELECT 1 FROM hub_apply) BEGIN INSERT INTO hub_outbox (collection, key, ts, hlc) VALUES ('appointments', CAST(NEW."id" AS TEXT), CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER), NULL) ON CONFLICT (collection, key) DO UPDATE SET ts = excluded.ts, hlc = NULL; END;
---
CREATE TRIGGER hub_insert_cycle_days AFTER INSERT ON "cycle_days" WHEN NOT EXISTS (SELECT 1 FROM hub_apply) BEGIN INSERT INTO hub_outbox (collection, key, ts, hlc) VALUES ('cycle_days', CAST(NEW."day" AS TEXT), CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER), NULL) ON CONFLICT (collection, key) DO UPDATE SET ts = excluded.ts, hlc = NULL; END;
---
CREATE TRIGGER hub_insert_diagnoses AFTER INSERT ON "diagnoses" WHEN NOT EXISTS (SELECT 1 FROM hub_apply) BEGIN INSERT INTO hub_outbox (collection, key, ts, hlc) VALUES ('diagnoses', CAST(NEW."id" AS TEXT), CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER), NULL) ON CONFLICT (collection, key) DO UPDATE SET ts = excluded.ts, hlc = NULL; END;
---
CREATE TRIGGER hub_insert_doctor_symptoms AFTER INSERT ON "doctor_symptoms" WHEN NOT EXISTS (SELECT 1 FROM hub_apply) BEGIN INSERT INTO hub_outbox (collection, key, ts, hlc) VALUES ('doctor_symptoms', json_array(NEW."doctor_id", NEW."symptom_id"), CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER), NULL) ON CONFLICT (collection, key) DO UPDATE SET ts = excluded.ts, hlc = NULL; END;
---
CREATE TRIGGER hub_insert_doctors AFTER INSERT ON "doctors" WHEN NOT EXISTS (SELECT 1 FROM hub_apply) BEGIN INSERT INTO hub_outbox (collection, key, ts, hlc) VALUES ('doctors', CAST(NEW."id" AS TEXT), CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER), NULL) ON CONFLICT (collection, key) DO UPDATE SET ts = excluded.ts, hlc = NULL; END;
---
CREATE TRIGGER hub_insert_fts_src AFTER INSERT ON "fts_src" WHEN NOT EXISTS (SELECT 1 FROM hub_apply) BEGIN INSERT INTO hub_outbox (collection, key, ts, hlc) VALUES ('fts_src', json_array(NEW."entity_type", NEW."entity_id"), CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER), NULL) ON CONFLICT (collection, key) DO UPDATE SET ts = excluded.ts, hlc = NULL; END;
---
CREATE TRIGGER hub_insert_medication_intakes AFTER INSERT ON "medication_intakes" WHEN NOT EXISTS (SELECT 1 FROM hub_apply) BEGIN INSERT INTO hub_outbox (collection, key, ts, hlc) VALUES ('medication_intakes', CAST(NEW."id" AS TEXT), CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER), NULL) ON CONFLICT (collection, key) DO UPDATE SET ts = excluded.ts, hlc = NULL; END;
---
CREATE TRIGGER hub_insert_medication_schedules AFTER INSERT ON "medication_schedules" WHEN NOT EXISTS (SELECT 1 FROM hub_apply) BEGIN INSERT INTO hub_outbox (collection, key, ts, hlc) VALUES ('medication_schedules', CAST(NEW."id" AS TEXT), CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER), NULL) ON CONFLICT (collection, key) DO UPDATE SET ts = excluded.ts, hlc = NULL; END;
---
CREATE TRIGGER hub_insert_medications AFTER INSERT ON "medications" WHEN NOT EXISTS (SELECT 1 FROM hub_apply) BEGIN INSERT INTO hub_outbox (collection, key, ts, hlc) VALUES ('medications', CAST(NEW."id" AS TEXT), CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER), NULL) ON CONFLICT (collection, key) DO UPDATE SET ts = excluded.ts, hlc = NULL; END;
---
CREATE TRIGGER hub_insert_mrs_assessments AFTER INSERT ON "mrs_assessments" WHEN NOT EXISTS (SELECT 1 FROM hub_apply) BEGIN INSERT INTO hub_outbox (collection, key, ts, hlc) VALUES ('mrs_assessments', CAST(NEW."id" AS TEXT), CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER), NULL) ON CONFLICT (collection, key) DO UPDATE SET ts = excluded.ts, hlc = NULL; END;
---
CREATE TRIGGER hub_insert_notes AFTER INSERT ON "notes" WHEN NOT EXISTS (SELECT 1 FROM hub_apply) BEGIN INSERT INTO hub_outbox (collection, key, ts, hlc) VALUES ('notes', CAST(NEW."id" AS TEXT), CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER), NULL) ON CONFLICT (collection, key) DO UPDATE SET ts = excluded.ts, hlc = NULL; END;
---
CREATE TRIGGER hub_insert_pharmacies AFTER INSERT ON "pharmacies" WHEN NOT EXISTS (SELECT 1 FROM hub_apply) BEGIN INSERT INTO hub_outbox (collection, key, ts, hlc) VALUES ('pharmacies', CAST(NEW."id" AS TEXT), CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER), NULL) ON CONFLICT (collection, key) DO UPDATE SET ts = excluded.ts, hlc = NULL; END;
---
CREATE TRIGGER hub_insert_pregnancies AFTER INSERT ON "pregnancies" WHEN NOT EXISTS (SELECT 1 FROM hub_apply) BEGIN INSERT INTO hub_outbox (collection, key, ts, hlc) VALUES ('pregnancies', CAST(NEW."id" AS TEXT), CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER), NULL) ON CONFLICT (collection, key) DO UPDATE SET ts = excluded.ts, hlc = NULL; END;
---
CREATE TRIGGER hub_insert_profiles AFTER INSERT ON "profiles" WHEN NOT EXISTS (SELECT 1 FROM hub_apply) BEGIN INSERT INTO hub_outbox (collection, key, ts, hlc) VALUES ('profile', CAST(NEW."id" AS TEXT), CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER), NULL) ON CONFLICT (collection, key) DO UPDATE SET ts = excluded.ts, hlc = NULL; END;
---
CREATE TRIGGER hub_insert_psych_assessments AFTER INSERT ON "psych_assessments" WHEN NOT EXISTS (SELECT 1 FROM hub_apply) BEGIN INSERT INTO hub_outbox (collection, key, ts, hlc) VALUES ('psych_assessments', CAST(NEW."id" AS TEXT), CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER), NULL) ON CONFLICT (collection, key) DO UPDATE SET ts = excluded.ts, hlc = NULL; END;
---
CREATE TRIGGER hub_insert_reminder_symptoms AFTER INSERT ON "reminder_symptoms" WHEN NOT EXISTS (SELECT 1 FROM hub_apply) BEGIN INSERT INTO hub_outbox (collection, key, ts, hlc) VALUES ('reminder_symptoms', json_array(NEW."reminder_id", NEW."symptom_id"), CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER), NULL) ON CONFLICT (collection, key) DO UPDATE SET ts = excluded.ts, hlc = NULL; END;
---
CREATE TRIGGER hub_insert_reminders AFTER INSERT ON "reminders" WHEN NOT EXISTS (SELECT 1 FROM hub_apply) BEGIN INSERT INTO hub_outbox (collection, key, ts, hlc) VALUES ('reminders', CAST(NEW."id" AS TEXT), CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER), NULL) ON CONFLICT (collection, key) DO UPDATE SET ts = excluded.ts, hlc = NULL; END;
---
CREATE TRIGGER hub_insert_reports AFTER INSERT ON "reports" WHEN NOT EXISTS (SELECT 1 FROM hub_apply) BEGIN INSERT INTO hub_outbox (collection, key, ts, hlc) VALUES ('reports', CAST(NEW."id" AS TEXT), CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER), NULL) ON CONFLICT (collection, key) DO UPDATE SET ts = excluded.ts, hlc = NULL; END;
---
CREATE TRIGGER hub_insert_symptom_media AFTER INSERT ON "symptom_media" WHEN NOT EXISTS (SELECT 1 FROM hub_apply) BEGIN INSERT INTO hub_outbox (collection, key, ts, hlc) VALUES ('symptom_media', CAST(NEW."id" AS TEXT), CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER), NULL) ON CONFLICT (collection, key) DO UPDATE SET ts = excluded.ts, hlc = NULL; END;
---
CREATE TRIGGER hub_insert_symptom_observations AFTER INSERT ON "symptom_observations" WHEN NOT EXISTS (SELECT 1 FROM hub_apply) BEGIN INSERT INTO hub_outbox (collection, key, ts, hlc) VALUES ('symptom_observations', CAST(NEW."id" AS TEXT), CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER), NULL) ON CONFLICT (collection, key) DO UPDATE SET ts = excluded.ts, hlc = NULL; END;
---
CREATE TRIGGER hub_insert_symptoms AFTER INSERT ON "symptoms" WHEN NOT EXISTS (SELECT 1 FROM hub_apply) BEGIN INSERT INTO hub_outbox (collection, key, ts, hlc) VALUES ('symptoms', CAST(NEW."id" AS TEXT), CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER), NULL) ON CONFLICT (collection, key) DO UPDATE SET ts = excluded.ts, hlc = NULL; END;
---
CREATE TRIGGER hub_insert_vaccinations AFTER INSERT ON "vaccinations" WHEN NOT EXISTS (SELECT 1 FROM hub_apply) BEGIN INSERT INTO hub_outbox (collection, key, ts, hlc) VALUES ('vaccinations', CAST(NEW."id" AS TEXT), CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER), NULL) ON CONFLICT (collection, key) DO UPDATE SET ts = excluded.ts, hlc = NULL; END;
---
CREATE TRIGGER hub_update_appointment_diagnoses AFTER UPDATE ON "appointment_diagnoses" WHEN NOT EXISTS (SELECT 1 FROM hub_apply) BEGIN INSERT INTO hub_outbox (collection, key, ts, hlc) VALUES ('appointment_diagnoses', json_array(NEW."appointment_id", NEW."diagnosis_id"), CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER), NULL) ON CONFLICT (collection, key) DO UPDATE SET ts = excluded.ts, hlc = NULL; END;
---
CREATE TRIGGER hub_update_appointment_symptoms AFTER UPDATE ON "appointment_symptoms" WHEN NOT EXISTS (SELECT 1 FROM hub_apply) BEGIN INSERT INTO hub_outbox (collection, key, ts, hlc) VALUES ('appointment_symptoms', json_array(NEW."appointment_id", NEW."symptom_id"), CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER), NULL) ON CONFLICT (collection, key) DO UPDATE SET ts = excluded.ts, hlc = NULL; END;
---
CREATE TRIGGER hub_update_appointments AFTER UPDATE ON "appointments" WHEN NOT EXISTS (SELECT 1 FROM hub_apply) BEGIN INSERT INTO hub_outbox (collection, key, ts, hlc) VALUES ('appointments', CAST(NEW."id" AS TEXT), CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER), NULL) ON CONFLICT (collection, key) DO UPDATE SET ts = excluded.ts, hlc = NULL; END;
---
CREATE TRIGGER hub_update_cycle_days AFTER UPDATE ON "cycle_days" WHEN NOT EXISTS (SELECT 1 FROM hub_apply) BEGIN INSERT INTO hub_outbox (collection, key, ts, hlc) VALUES ('cycle_days', CAST(NEW."day" AS TEXT), CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER), NULL) ON CONFLICT (collection, key) DO UPDATE SET ts = excluded.ts, hlc = NULL; END;
---
CREATE TRIGGER hub_update_diagnoses AFTER UPDATE ON "diagnoses" WHEN NOT EXISTS (SELECT 1 FROM hub_apply) BEGIN INSERT INTO hub_outbox (collection, key, ts, hlc) VALUES ('diagnoses', CAST(NEW."id" AS TEXT), CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER), NULL) ON CONFLICT (collection, key) DO UPDATE SET ts = excluded.ts, hlc = NULL; END;
---
CREATE TRIGGER hub_update_doctor_symptoms AFTER UPDATE ON "doctor_symptoms" WHEN NOT EXISTS (SELECT 1 FROM hub_apply) BEGIN INSERT INTO hub_outbox (collection, key, ts, hlc) VALUES ('doctor_symptoms', json_array(NEW."doctor_id", NEW."symptom_id"), CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER), NULL) ON CONFLICT (collection, key) DO UPDATE SET ts = excluded.ts, hlc = NULL; END;
---
CREATE TRIGGER hub_update_doctors AFTER UPDATE ON "doctors" WHEN NOT EXISTS (SELECT 1 FROM hub_apply) BEGIN INSERT INTO hub_outbox (collection, key, ts, hlc) VALUES ('doctors', CAST(NEW."id" AS TEXT), CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER), NULL) ON CONFLICT (collection, key) DO UPDATE SET ts = excluded.ts, hlc = NULL; END;
---
CREATE TRIGGER hub_update_fts_src AFTER UPDATE ON "fts_src" WHEN NOT EXISTS (SELECT 1 FROM hub_apply) BEGIN INSERT INTO hub_outbox (collection, key, ts, hlc) VALUES ('fts_src', json_array(NEW."entity_type", NEW."entity_id"), CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER), NULL) ON CONFLICT (collection, key) DO UPDATE SET ts = excluded.ts, hlc = NULL; END;
---
CREATE TRIGGER hub_update_medication_intakes AFTER UPDATE ON "medication_intakes" WHEN NOT EXISTS (SELECT 1 FROM hub_apply) BEGIN INSERT INTO hub_outbox (collection, key, ts, hlc) VALUES ('medication_intakes', CAST(NEW."id" AS TEXT), CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER), NULL) ON CONFLICT (collection, key) DO UPDATE SET ts = excluded.ts, hlc = NULL; END;
---
CREATE TRIGGER hub_update_medication_schedules AFTER UPDATE ON "medication_schedules" WHEN NOT EXISTS (SELECT 1 FROM hub_apply) BEGIN INSERT INTO hub_outbox (collection, key, ts, hlc) VALUES ('medication_schedules', CAST(NEW."id" AS TEXT), CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER), NULL) ON CONFLICT (collection, key) DO UPDATE SET ts = excluded.ts, hlc = NULL; END;
---
CREATE TRIGGER hub_update_medications AFTER UPDATE ON "medications" WHEN NOT EXISTS (SELECT 1 FROM hub_apply) BEGIN INSERT INTO hub_outbox (collection, key, ts, hlc) VALUES ('medications', CAST(NEW."id" AS TEXT), CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER), NULL) ON CONFLICT (collection, key) DO UPDATE SET ts = excluded.ts, hlc = NULL; END;
---
CREATE TRIGGER hub_update_mrs_assessments AFTER UPDATE ON "mrs_assessments" WHEN NOT EXISTS (SELECT 1 FROM hub_apply) BEGIN INSERT INTO hub_outbox (collection, key, ts, hlc) VALUES ('mrs_assessments', CAST(NEW."id" AS TEXT), CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER), NULL) ON CONFLICT (collection, key) DO UPDATE SET ts = excluded.ts, hlc = NULL; END;
---
CREATE TRIGGER hub_update_notes AFTER UPDATE ON "notes" WHEN NOT EXISTS (SELECT 1 FROM hub_apply) BEGIN INSERT INTO hub_outbox (collection, key, ts, hlc) VALUES ('notes', CAST(NEW."id" AS TEXT), CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER), NULL) ON CONFLICT (collection, key) DO UPDATE SET ts = excluded.ts, hlc = NULL; END;
---
CREATE TRIGGER hub_update_pharmacies AFTER UPDATE ON "pharmacies" WHEN NOT EXISTS (SELECT 1 FROM hub_apply) BEGIN INSERT INTO hub_outbox (collection, key, ts, hlc) VALUES ('pharmacies', CAST(NEW."id" AS TEXT), CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER), NULL) ON CONFLICT (collection, key) DO UPDATE SET ts = excluded.ts, hlc = NULL; END;
---
CREATE TRIGGER hub_update_pregnancies AFTER UPDATE ON "pregnancies" WHEN NOT EXISTS (SELECT 1 FROM hub_apply) BEGIN INSERT INTO hub_outbox (collection, key, ts, hlc) VALUES ('pregnancies', CAST(NEW."id" AS TEXT), CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER), NULL) ON CONFLICT (collection, key) DO UPDATE SET ts = excluded.ts, hlc = NULL; END;
---
CREATE TRIGGER hub_update_profiles AFTER UPDATE ON "profiles" WHEN NOT EXISTS (SELECT 1 FROM hub_apply) BEGIN INSERT INTO hub_outbox (collection, key, ts, hlc) VALUES ('profile', CAST(NEW."id" AS TEXT), CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER), NULL) ON CONFLICT (collection, key) DO UPDATE SET ts = excluded.ts, hlc = NULL; END;
---
CREATE TRIGGER hub_update_psych_assessments AFTER UPDATE ON "psych_assessments" WHEN NOT EXISTS (SELECT 1 FROM hub_apply) BEGIN INSERT INTO hub_outbox (collection, key, ts, hlc) VALUES ('psych_assessments', CAST(NEW."id" AS TEXT), CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER), NULL) ON CONFLICT (collection, key) DO UPDATE SET ts = excluded.ts, hlc = NULL; END;
---
CREATE TRIGGER hub_update_reminder_symptoms AFTER UPDATE ON "reminder_symptoms" WHEN NOT EXISTS (SELECT 1 FROM hub_apply) BEGIN INSERT INTO hub_outbox (collection, key, ts, hlc) VALUES ('reminder_symptoms', json_array(NEW."reminder_id", NEW."symptom_id"), CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER), NULL) ON CONFLICT (collection, key) DO UPDATE SET ts = excluded.ts, hlc = NULL; END;
---
CREATE TRIGGER hub_update_reminders AFTER UPDATE ON "reminders" WHEN NOT EXISTS (SELECT 1 FROM hub_apply) BEGIN INSERT INTO hub_outbox (collection, key, ts, hlc) VALUES ('reminders', CAST(NEW."id" AS TEXT), CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER), NULL) ON CONFLICT (collection, key) DO UPDATE SET ts = excluded.ts, hlc = NULL; END;
---
CREATE TRIGGER hub_update_reports AFTER UPDATE ON "reports" WHEN NOT EXISTS (SELECT 1 FROM hub_apply) BEGIN INSERT INTO hub_outbox (collection, key, ts, hlc) VALUES ('reports', CAST(NEW."id" AS TEXT), CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER), NULL) ON CONFLICT (collection, key) DO UPDATE SET ts = excluded.ts, hlc = NULL; END;
---
CREATE TRIGGER hub_update_symptom_media AFTER UPDATE ON "symptom_media" WHEN NOT EXISTS (SELECT 1 FROM hub_apply) BEGIN INSERT INTO hub_outbox (collection, key, ts, hlc) VALUES ('symptom_media', CAST(NEW."id" AS TEXT), CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER), NULL) ON CONFLICT (collection, key) DO UPDATE SET ts = excluded.ts, hlc = NULL; END;
---
CREATE TRIGGER hub_update_symptom_observations AFTER UPDATE ON "symptom_observations" WHEN NOT EXISTS (SELECT 1 FROM hub_apply) BEGIN INSERT INTO hub_outbox (collection, key, ts, hlc) VALUES ('symptom_observations', CAST(NEW."id" AS TEXT), CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER), NULL) ON CONFLICT (collection, key) DO UPDATE SET ts = excluded.ts, hlc = NULL; END;
---
CREATE TRIGGER hub_update_symptoms AFTER UPDATE ON "symptoms" WHEN NOT EXISTS (SELECT 1 FROM hub_apply) BEGIN INSERT INTO hub_outbox (collection, key, ts, hlc) VALUES ('symptoms', CAST(NEW."id" AS TEXT), CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER), NULL) ON CONFLICT (collection, key) DO UPDATE SET ts = excluded.ts, hlc = NULL; END;
---
CREATE TRIGGER hub_update_vaccinations AFTER UPDATE ON "vaccinations" WHEN NOT EXISTS (SELECT 1 FROM hub_apply) BEGIN INSERT INTO hub_outbox (collection, key, ts, hlc) VALUES ('vaccinations', CAST(NEW."id" AS TEXT), CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER), NULL) ON CONFLICT (collection, key) DO UPDATE SET ts = excluded.ts, hlc = NULL; END;
