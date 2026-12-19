-- Migration 0003: Anonymous grade-year, college, major, and class distribution on installs
-- Privacy-safe aggregate cohort labels only (no student IDs or personal names).

ALTER TABLE installs ADD COLUMN grade_year TEXT NOT NULL DEFAULT '';
ALTER TABLE installs ADD COLUMN college TEXT NOT NULL DEFAULT '';
ALTER TABLE installs ADD COLUMN major TEXT NOT NULL DEFAULT '';
ALTER TABLE installs ADD COLUMN class_name TEXT NOT NULL DEFAULT '';

CREATE INDEX IF NOT EXISTS idx_installs_grade_year ON installs(grade_year);
CREATE INDEX IF NOT EXISTS idx_installs_major ON installs(major);
CREATE INDEX IF NOT EXISTS idx_installs_class_name ON installs(class_name);
