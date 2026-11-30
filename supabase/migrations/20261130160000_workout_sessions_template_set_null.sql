-- ============================================================
-- MIGRAÇÃO — Fix FK workout_sessions → workout_templates (#133)
-- A FK original não incluía ON DELETE, impedindo a exclusão de
-- workout_templates que já possuem histórico de sessões.
-- Com ON DELETE SET NULL, ao deletar uma ficha, as sessões
-- concluídas preservam o histórico com template_id nulo.
-- ============================================================

ALTER TABLE workout_sessions
  DROP CONSTRAINT workout_sessions_template_id_fkey,
  ADD CONSTRAINT workout_sessions_template_id_fkey
    FOREIGN KEY (template_id) REFERENCES workout_templates(id) ON DELETE SET NULL;
