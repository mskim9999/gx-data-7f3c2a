-- 글로벌 상장사 데이터 스크리너: Supabase(Postgres) 스키마
-- 여러 번 실행해도 안전하다(IF NOT EXISTS / OR REPLACE). GitHub Actions가 적재 전에 매번 실행한다.
-- 화면은 Supabase가 자동으로 만드는 읽기 전용 API(PostgREST)로 이 테이블과 함수를 조회한다.

-- 1) 상장사: 한 줄 = 한 종목. r은 data.json의 원래 행(화면 표시용), 나머지는 거르고 정렬할 계산값.
create table if not exists public.companies (
  id text primary key,            -- 국가:시장:티커
  c text not null, b text not null, t text not null,
  n text collate "ko-x-icu",      -- 글자 열은 화면과 같은 한국어 순서로 정렬한다
  sec text collate "ko-x-icu",    -- 업종(대): sector_map.json의 공통 대분류
  ind text collate "ko-x-icu", cur text,
  ord smallint,                   -- 국가 정렬 순서(US 0, JP 1, KR 2, CN 3)
  seq integer,                    -- data.json의 줄 순서(값이 같을 때 화면과 같은 순서로 보이게)
  mc double precision,            -- 시가총액(원화, 백만 원)
  p double precision, pd text, fy_last text, ny integer,
  has_mc boolean, has_fy boolean, has_tt boolean, has_cfo boolean, has_assets boolean, has_debt boolean,
  q boolean, pxerr boolean,
  -- 가치 지표(화면의 계산식과 같음)
  per double precision, pbr double precision, psr double precision, pcr double precision, peg double precision,
  roe double precision, growth double precision, opm double precision, npm double precision, nig double precision,
  fcfy double precision, der double precision, is_loss boolean, eni_ok boolean,
  -- 정렬 키: 금액은 원화 환산값
  k_price double precision, k_rev double precision, k_op double precision, k_ni double precision,
  k_cfo double precision, k_capex double precision, k_fcf double precision, k_afcf double precision,
  k_assets double precision, k_liab double precision, k_equity double precision, k_cash double precision,
  k_debt double precision, k_gp double precision,
  k_tt_rev double precision, k_tt_op double precision, k_tt_ni double precision, k_tt_cfo double precision,
  k_tt_capex double precision, k_tt_fcf double precision, tt_bs text, tt_pe text,
  -- 조합 필터 값(화면 단위 그대로: %, 억 원, 조 원)
  cf_per double precision, cf_pbr double precision, cf_psr double precision, cf_pcr double precision, cf_peg double precision,
  cf_roe double precision, cf_opm double precision, cf_npm double precision, cf_g double precision, cf_nig double precision,
  cf_cfo double precision, cf_fcf double precision, cf_fcfy double precision, cf_cfni double precision, cf_cfyr double precision,
  cf_der double precision, cf_mc double precision, cf_rev double precision, cf_ni double precision,
  -- 빠른 조건(칩)
  pf_lowper boolean, pf_roe boolean, pf_grow boolean, pf_opm boolean, pf_loss boolean, pf_fcfneg boolean,
  pf_netcash boolean, pf_ttm boolean, pf_noann boolean,
  r jsonb not null,
  loaded_at timestamptz not null default now()
);
create index if not exists companies_c_b on public.companies (c, b);
create index if not exists companies_mc on public.companies (mc desc nulls last);
create index if not exists companies_ind on public.companies (c, ind);
create index if not exists companies_sec on public.companies (sec);

-- 2) 시세 이력: 적재할 때마다 종목별 (시세 기준일, 주가, 시가총액, PER, PBR)을 쌓는다. 180일 지난 것은 지운다.
create table if not exists public.company_daily (
  d date not null, id text not null, p double precision, mc double precision, per double precision, pbr double precision,
  primary key (d, id)
);

-- 3) 미국 ETF: r은 etf.json의 원래 행
create table if not exists public.etfs (
  t text primary key, n text, cat text, ac text, aum double precision, er double precision, yld double precision,
  p double precision, r1y double precision, r jsonb not null, loaded_at timestamptz not null default now()
);

-- 4) 기준일·환율·수집 현황 표 같은 파일 단위 정보
create table if not exists public.meta (k text primary key, v jsonb not null, loaded_at timestamptz not null default now());

-- 읽기 전용 공개: 익명(anon) 사용자는 조회만 할 수 있다. 쓰기는 적재용 DB 계정만.
alter table public.companies enable row level security;
alter table public.company_daily enable row level security;
alter table public.etfs enable row level security;
alter table public.meta enable row level security;
do $$ begin
  if not exists (select 1 from pg_policies where tablename = 'companies' and policyname = 'public read') then
    create policy "public read" on public.companies for select to anon, authenticated using (true); end if;
  if not exists (select 1 from pg_policies where tablename = 'company_daily' and policyname = 'public read') then
    create policy "public read" on public.company_daily for select to anon, authenticated using (true); end if;
  if not exists (select 1 from pg_policies where tablename = 'etfs' and policyname = 'public read') then
    create policy "public read" on public.etfs for select to anon, authenticated using (true); end if;
  if not exists (select 1 from pg_policies where tablename = 'meta' and policyname = 'public read') then
    create policy "public read" on public.meta for select to anon, authenticated using (true); end if;
end $$;
revoke insert, update, delete, truncate on public.companies, public.company_daily, public.etfs, public.meta from anon, authenticated;
grant select on public.companies, public.company_daily, public.etfs, public.meta to anon, authenticated;

-- 화면용 집계 함수 (조회 전용). p_c 'ALL' = 전체 국가, p_b 'ALL' = 전체 시장.
create or replace function public.board_list()
returns table (c text, b text, n bigint) language sql stable security invoker as $$
  select c, b, count(*) from public.companies group by c, b
$$;

create or replace function public.sector_counts(p_c text, p_b text)
returns table (sec text, n bigint) language sql stable security invoker as $$
  select sec, count(*) from public.companies
  where (p_c = 'ALL' or c = p_c) and (p_b = 'ALL' or c || '|' || b = p_b) and sec is not null
  group by sec
$$;

-- p_s: 업종(대). 'ALL' = 전체
create or replace function public.industry_counts(p_c text, p_b text, p_s text)
returns table (ind text, n bigint) language sql stable security invoker as $$
  select ind, count(*) from public.companies
  where (p_c = 'ALL' or c = p_c) and (p_b = 'ALL' or c || '|' || b = p_b) and (p_s = 'ALL' or sec = p_s)
    and ind is not null and ind <> ''
  group by ind
$$;

-- 업종 비교: 업종 내 중앙값(값이 3개 미만이면 비움), 기업 5개 이상 업종만
create or replace function public.industry_stats(p_c text, p_b text)
returns table (k text, n bigint, mc double precision, per double precision, pbr double precision, psr double precision,
  roe double precision, opm double precision, g double precision, fy double precision, loss double precision)
language sql stable security invoker as $$
  with x as (select * from public.companies
    where (p_c = 'ALL' or c = p_c) and (p_b = 'ALL' or c || '|' || b = p_b) and ind is not null and ind <> '')
  select ind, count(*), nullif(sum(coalesce(mc, 0)), 0),
    case when count(per) >= 3 then percentile_cont(0.5) within group (order by per) end,
    case when count(pbr) >= 3 then percentile_cont(0.5) within group (order by pbr) end,
    case when count(psr) >= 3 then percentile_cont(0.5) within group (order by psr) end,
    case when count(roe) >= 3 then percentile_cont(0.5) within group (order by roe) end,
    case when count(opm) >= 3 then percentile_cont(0.5) within group (order by opm) end,
    case when count(growth) >= 3 then percentile_cont(0.5) within group (order by growth) end,
    case when count(fcfy) >= 3 then percentile_cont(0.5) within group (order by fcfy) end,
    case when count(*) filter (where eni_ok) >= 3
      then (count(*) filter (where eni_ok and is_loss))::double precision / count(*) filter (where eni_ok) end
  from x group by ind having count(*) >= 5
$$;

-- 수집 현황: 항목별로 값이 있는 기업 수
create or replace function public.coverage_stats(p_c text, p_b text)
returns jsonb language sql stable security invoker as $$
  select jsonb_build_object(
    'n', count(*), 'mc', count(*) filter (where has_mc), 'fy', count(*) filter (where has_fy), 'tt', count(*) filter (where has_tt),
    'rev', count(*) filter (where r->'a_revenue'->-1 not in ('null'::jsonb)),
    'op', count(*) filter (where r->'a_operating_income'->-1 not in ('null'::jsonb)),
    'ni', count(*) filter (where r->'a_net_income_parent'->-1 not in ('null'::jsonb)),
    'cfo', count(*) filter (where r->'a_cfo'->-1 not in ('null'::jsonb)),
    'capex', count(*) filter (where r->'a_capex'->-1 not in ('null'::jsonb)),
    'fcf', count(*) filter (where r->'a_fcf'->-1 not in ('null'::jsonb)),
    'gp', count(*) filter (where r ? 'b_gross_profit' and r->'b_gross_profit' <> 'null'::jsonb),
    'assets', count(*) filter (where r ? 'b_total_assets' and r->'b_total_assets' <> 'null'::jsonb),
    'equity', count(*) filter (where r ? 'b_total_equity' and r->'b_total_equity' <> 'null'::jsonb),
    'cash', count(*) filter (where r ? 'b_cash' and r->'b_cash' <> 'null'::jsonb),
    'debt', count(*) filter (where r ? 'b_total_debt' and r->'b_total_debt' <> 'null'::jsonb),
    'ny3', count(*) filter (where coalesce(ny, 0) >= 3))
  from public.companies where (p_c = 'ALL' or c = p_c) and (p_b = 'ALL' or c || '|' || b = p_b)
$$;

grant execute on function public.board_list(), public.sector_counts(text, text), public.industry_counts(text, text, text), public.industry_stats(text, text),
  public.coverage_stats(text, text) to anon, authenticated;
