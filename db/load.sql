-- build_rows.py가 만든 CSV를 한 트랜잭션으로 바꿔 넣는다. 적재 중에도 화면은 이전 데이터를 본다.
-- psql -v dir=<build_rows.py 출력 폴더> -f db/load.sql
\set ON_ERROR_STOP on
begin;
create temp table s_companies (like public.companies including defaults) on commit drop;
create temp table s_etfs (like public.etfs including defaults) on commit drop;
create temp table s_meta (k text, v jsonb) on commit drop;
\set copyfile :dir '/copy.sql'
\i :copyfile
-- 너무 적게 들어오면(파일이 깨졌을 때) 멈춘다
do $$ begin
  if (select count(*) from s_companies) < 1000 then raise exception 'companies too few rows'; end if;
end $$;
delete from public.companies;
insert into public.companies select * from s_companies;
delete from public.etfs;
insert into public.etfs select * from s_etfs;
insert into public.meta (k, v) select k, v from s_meta on conflict (k) do update set v = excluded.v, loaded_at = now();
insert into public.company_daily (d, id, p, mc, per, pbr)
  select pd::date, id, p, mc, per, pbr from s_companies where pd ~ '^\d{4}-\d{2}-\d{2}$' and p is not null
  on conflict (d, id) do update set p = excluded.p, mc = excluded.mc, per = excluded.per, pbr = excluded.pbr;
delete from public.company_daily where d < current_date - 180;
commit;
select (select count(*) from public.companies) companies, (select count(*) from public.etfs) etfs,
  (select count(*) from public.company_daily) daily;
