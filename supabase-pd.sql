-- ============================================================
--  Plus Digital — طلبات الوكلاء وطلبات الأنظمة
--  شغّل الملف ده مرة واحدة من SQL Editor في Supabase.
--  الجداول مقفولة بالكامل (RLS بدون policies) — كل الوصول عبر الدوال.
-- ============================================================

create extension if not exists pgcrypto;

-- ---------- الجداول ----------
create table if not exists public.pd_settings (
  key text primary key,
  value text
);

create table if not exists public.pd_agent_requests (
  id uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now(),
  name text not null,
  phone text not null,
  city text,
  clients text,
  note text,
  status text not null default 'new'
);

create table if not exists public.pd_system_requests (
  id uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now(),
  name text not null,
  phone text not null,
  business text,
  kind text,
  note text,
  status text not null default 'new'
);

create index if not exists pd_agents_time_idx on public.pd_agent_requests (created_at desc);
create index if not exists pd_systems_time_idx on public.pd_system_requests (created_at desc);

alter table public.pd_settings enable row level security;
alter table public.pd_agent_requests enable row level security;
alter table public.pd_system_requests enable row level security;

-- مفيش أي policy: مفيش قراءة ولا كتابة مباشرة من الموقع.

-- ---------- حالة اللوحة ----------
create or replace function public.pd_status()
returns jsonb language sql security definer set search_path = public, extensions as $$
  select jsonb_build_object('ok', true,
    'initialized', exists(select 1 from pd_settings where key = 'pass_hash'));
$$;

-- ---------- أول مرة: كود التنشيط + كلمة سر المدير ----------
create or replace function public.pd_init(code text, newpass text)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
begin
  if exists(select 1 from pd_settings where key = 'pass_hash') then
    return jsonb_build_object('ok', false, 'error', 'already');
  end if;
  if coalesce(code, '') = '' or code <> coalesce((select value from pd_settings where key = 'activation_code'), '') then
    return jsonb_build_object('ok', false, 'error', 'code');
  end if;
  if length(coalesce(newpass, '')) < 6 then
    return jsonb_build_object('ok', false, 'error', 'short');
  end if;
  insert into pd_settings(key, value) values ('pass_hash', extensions.crypt(newpass, extensions.gen_salt('bf')))
    on conflict (key) do update set value = excluded.value;
  delete from pd_settings where key = 'activation_code';
  return jsonb_build_object('ok', true);
end $$;

-- ---------- الدخول وقراءة الطلبات ----------
create or replace function public.pd_admin(pass text)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare h text;
begin
  select value into h from pd_settings where key = 'pass_hash';
  if h is null or extensions.crypt(coalesce(pass, ''), h) <> h then
    return jsonb_build_object('ok', false, 'error', 'pass');
  end if;
  return jsonb_build_object('ok', true,
    'agents', coalesce((select jsonb_agg(to_jsonb(x) order by x.created_at desc) from pd_agent_requests x), '[]'::jsonb),
    'systems', coalesce((select jsonb_agg(to_jsonb(x) order by x.created_at desc) from pd_system_requests x), '[]'::jsonb));
end $$;

-- ---------- تغيير حالة الطلب ----------
create or replace function public.pd_set_status(pass text, kind text, rid uuid, st text)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare h text;
begin
  select value into h from pd_settings where key = 'pass_hash';
  if h is null or extensions.crypt(coalesce(pass, ''), h) <> h then
    return jsonb_build_object('ok', false, 'error', 'pass');
  end if;
  if st not in ('new', 'done') then
    return jsonb_build_object('ok', false, 'error', 'status');
  end if;
  if kind = 'agent' then
    update pd_agent_requests set status = st where id = rid;
  elsif kind = 'system' then
    update pd_system_requests set status = st where id = rid;
  else
    return jsonb_build_object('ok', false, 'error', 'kind');
  end if;
  return jsonb_build_object('ok', true);
end $$;

-- ---------- استقبال طلب وكيل من الموقع ----------
create or replace function public.pd_submit_agent(p jsonb)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare v_name text := trim(coalesce(p->>'name', ''));
        v_phone text := trim(coalesce(p->>'phone', ''));
        v_digits text := regexp_replace(coalesce(p->>'phone', ''), '\D', '', 'g');
begin
  if length(v_name) < 2 then return jsonb_build_object('ok', false, 'error', 'name'); end if;
  if length(v_digits) < 8 then return jsonb_build_object('ok', false, 'error', 'phone'); end if;
  if (select count(*) from pd_agent_requests where created_at > now() - interval '10 minutes') > 25 then
    return jsonb_build_object('ok', false, 'error', 'rate');
  end if;
  insert into pd_agent_requests(name, phone, city, clients, note)
  values (left(v_name, 80), left(v_phone, 25), left(coalesce(p->>'city', ''), 80),
          left(coalesce(p->>'clients', ''), 80), left(coalesce(p->>'note', ''), 1000));
  return jsonb_build_object('ok', true);
end $$;

-- ---------- استقبال طلب نظام من الموقع ----------
create or replace function public.pd_submit_system(p jsonb)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare v_name text := trim(coalesce(p->>'name', ''));
        v_phone text := trim(coalesce(p->>'phone', ''));
        v_digits text := regexp_replace(coalesce(p->>'phone', ''), '\D', '', 'g');
begin
  if length(v_name) < 2 then return jsonb_build_object('ok', false, 'error', 'name'); end if;
  if length(v_digits) < 8 then return jsonb_build_object('ok', false, 'error', 'phone'); end if;
  if (select count(*) from pd_system_requests where created_at > now() - interval '10 minutes') > 25 then
    return jsonb_build_object('ok', false, 'error', 'rate');
  end if;
  insert into pd_system_requests(name, phone, business, kind, note)
  values (left(v_name, 80), left(v_phone, 25), left(coalesce(p->>'business', ''), 80),
          left(coalesce(p->>'kind', ''), 80), left(coalesce(p->>'note', ''), 1000));
  return jsonb_build_object('ok', true);
end $$;

-- ---------- الصلاحيات ----------
grant execute on function public.pd_status() to anon, authenticated;
grant execute on function public.pd_init(text, text) to anon, authenticated;
grant execute on function public.pd_admin(text) to anon, authenticated;
grant execute on function public.pd_set_status(text, text, uuid, text) to anon, authenticated;
grant execute on function public.pd_submit_agent(jsonb) to anon, authenticated;
grant execute on function public.pd_submit_system(jsonb) to anon, authenticated;

-- ---------- كود التنشيط (يتشال أوتوماتيك أول ما تحدد كلمة السر) ----------
insert into public.pd_settings(key, value) values ('activation_code', 'PD7K4M')
  on conflict (key) do nothing;

-- ---------- إعدادات صفحة المعرض (سوق سيارات معرض أوتوزين) ----------
create table if not exists public.pd_showroom (
  id int primary key default 1,
  updated_at timestamptz not null default now(),
  phone text,
  whatsapp text,
  address text,
  banner_url text,
  video_url text,
  facebook text,
  instagram text,
  tiktok text,
  constraint pd_showroom_single check (id = 1)
);
alter table public.pd_showroom enable row level security;
insert into public.pd_showroom(id) values (1) on conflict do nothing;

create or replace function public.pd_showroom_get()
returns jsonb language sql security definer set search_path = public as $$
  select coalesce((select to_jsonb(x) from public.pd_showroom x where x.id = 1), '{}'::jsonb);
$$;

create or replace function public.pd_showroom_save(pass text, p jsonb)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare h text;
begin
  select value into h from public.pd_settings where key = 'pass_hash';
  if h is null or extensions.crypt(coalesce(pass, ''), h) <> h then
    return jsonb_build_object('ok', false, 'error', 'pass');
  end if;
  update public.pd_showroom set
    phone      = left(coalesce(p->>'phone', ''), 30),
    whatsapp   = left(coalesce(p->>'whatsapp', ''), 30),
    address    = left(coalesce(p->>'address', ''), 200),
    banner_url = left(coalesce(p->>'banner_url', ''), 500),
    video_url  = left(coalesce(p->>'video_url', ''), 500),
    facebook   = left(coalesce(p->>'facebook', ''), 300),
    instagram  = left(coalesce(p->>'instagram', ''), 300),
    tiktok     = left(coalesce(p->>'tiktok', ''), 300),
    updated_at = now()
  where id = 1;
  return jsonb_build_object('ok', true);
end $$;

grant execute on function public.pd_showroom_get() to anon, authenticated;
grant execute on function public.pd_showroom_save(text, jsonb) to anon, authenticated;

-- ---------- مخزون عربيات المعرض ----------
create table if not exists public.pd_cars (
  id uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now(),
  name text not null,
  year int,
  price text,
  km text,
  gear text,
  note text,
  photos text[] not null default '{}',
  hidden boolean not null default false,
  sort_order int not null default 0
);
alter table public.pd_cars enable row level security;

create or replace function public.pd_cars_list()
returns jsonb language sql security definer set search_path = public as $$
  select coalesce(jsonb_agg(to_jsonb(c) order by c.sort_order, c.created_at desc), '[]'::jsonb)
  from public.pd_cars c where c.hidden = false;
$$;

create or replace function public.pd_cars_admin(pass text)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare h text;
begin
  select value into h from public.pd_settings where key = 'pass_hash';
  if h is null or extensions.crypt(coalesce(pass, ''), h) <> h then
    return jsonb_build_object('ok', false, 'error', 'pass');
  end if;
  return jsonb_build_object('ok', true, 'cars', coalesce((
    select jsonb_agg(to_jsonb(c) order by c.sort_order, c.created_at desc) from public.pd_cars c), '[]'::jsonb));
end $$;

create or replace function public.pd_car_save(pass text, p jsonb)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare h text; v_id uuid;
begin
  select value into h from public.pd_settings where key = 'pass_hash';
  if h is null or extensions.crypt(coalesce(pass, ''), h) <> h then
    return jsonb_build_object('ok', false, 'error', 'pass');
  end if;
  if length(trim(coalesce(p->>'name', ''))) < 2 then
    return jsonb_build_object('ok', false, 'error', 'name');
  end if;
  v_id := nullif(p->>'id', '')::uuid;
  if v_id is null then
    insert into public.pd_cars(name, year, price, km, gear, note, photos, hidden, sort_order)
    values (left(trim(p->>'name'), 80),
            nullif(regexp_replace(coalesce(p->>'year',''), '\D', '', 'g'), '')::int,
            left(coalesce(p->>'price',''), 30),
            left(coalesce(p->>'km',''), 30),
            left(coalesce(p->>'gear',''), 30),
            left(coalesce(p->>'note',''), 500),
            coalesce(array(select jsonb_array_elements_text(coalesce(p->'photos','[]'::jsonb))), '{}'),
            coalesce((p->>'hidden')::boolean, false),
            coalesce((p->>'sort_order')::int, 0))
    returning id into v_id;
  else
    update public.pd_cars set
      name = left(trim(p->>'name'), 80),
      year = nullif(regexp_replace(coalesce(p->>'year',''), '\D', '', 'g'), '')::int,
      price = left(coalesce(p->>'price',''), 30),
      km = left(coalesce(p->>'km',''), 30),
      gear = left(coalesce(p->>'gear',''), 30),
      note = left(coalesce(p->>'note',''), 500),
      photos = coalesce(array(select jsonb_array_elements_text(coalesce(p->'photos','[]'::jsonb))), '{}'),
      hidden = coalesce((p->>'hidden')::boolean, false),
      sort_order = coalesce((p->>'sort_order')::int, 0)
    where id = v_id;
  end if;
  return jsonb_build_object('ok', true, 'id', v_id);
end $$;

create or replace function public.pd_car_delete(pass text, rid uuid)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare h text;
begin
  select value into h from public.pd_settings where key = 'pass_hash';
  if h is null or extensions.crypt(coalesce(pass, ''), h) <> h then
    return jsonb_build_object('ok', false, 'error', 'pass');
  end if;
  delete from public.pd_cars where id = rid;
  return jsonb_build_object('ok', true);
end $$;

grant execute on function public.pd_cars_list() to anon, authenticated;
grant execute on function public.pd_cars_admin(text) to anon, authenticated;
grant execute on function public.pd_car_save(text, jsonb) to anon, authenticated;
grant execute on function public.pd_car_delete(text, uuid) to anon, authenticated;

-- ---------- مجلد الصور (صور العربيات والبانر) ----------
insert into storage.buckets (id, name, public)
values ('showroom', 'showroom', true)
on conflict (id) do nothing;

do $$
begin
  if not exists (select 1 from pg_policies where schemaname='storage' and tablename='objects' and policyname='showroom_public_read') then
    create policy showroom_public_read on storage.objects for select using (bucket_id = 'showroom');
  end if;
  if not exists (select 1 from pg_policies where schemaname='storage' and tablename='objects' and policyname='showroom_admin_write') then
    create policy showroom_admin_write on storage.objects for insert to anon with check (bucket_id = 'showroom');
  end if;
  if not exists (select 1 from pg_policies where schemaname='storage' and tablename='objects' and policyname='showroom_admin_delete') then
    create policy showroom_admin_delete on storage.objects for delete to anon using (bucket_id = 'showroom');
  end if;
end $$;
