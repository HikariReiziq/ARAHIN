-- Apply after 202612110003_indoor_plans.sql and 202612120006_profiles_and_claim_proofs.sql.
-- Hardens the indoor_plans revision trigger for authenticated UPDATE calls
-- while preserving least-privilege column-scoped UPDATE grants on (name, document, revision).
begin;

create or replace function arahin_private.advance_plan_revision() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  new.revision = pg_catalog.gen_random_uuid();
  return new;
end $$;

drop trigger if exists indoor_plan_revision on public.indoor_plans;
create trigger indoor_plan_revision before update on public.indoor_plans
for each row execute function arahin_private.advance_plan_revision();

grant select on public.indoor_plans to anon, authenticated;
grant insert, update(name, document, revision), delete on public.indoor_plans to authenticated;

commit;
