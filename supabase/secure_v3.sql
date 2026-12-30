-- Isolated v3 API: does not alter or read legacy incubator tables or functions.
-- Provisioning is performed by the owner over an authorized admin connection.
begin;
create extension if not exists pgcrypto with schema extensions;
create schema if not exists egg_secure;
revoke all on schema egg_secure from public, anon, authenticated;
create table if not exists egg_secure.devices (
  id uuid primary key default gen_random_uuid(),
  writer_hash text not null unique,
  reader_hash text not null unique,
  pin_hash text not null,
  pin_fails int not null default 0,
  pin_locked_until timestamptz,
  state jsonb not null default '{}',
  seen_at timestamptz,
  cmd jsonb not null default '{}',
  cmd_id bigint not null default 0,
  cmd_at timestamptz,
  acked_id bigint not null default 0,
  app jsonb not null default '{}',
  app_updated bigint not null default 0
);
create table if not exists egg_secure.readings (
  device uuid not null references egg_secure.devices on delete cascade,
  at timestamptz not null default now(),
  t real, h real
);
create index if not exists egg_secure_readings_idx on egg_secure.readings(device,at desc);
create table if not exists egg_secure.batches (
  device uuid not null references egg_secure.devices on delete cascade,
  id text not null check(length(id) between 1 and 100),
  data jsonb not null default '{}', updated bigint not null, deleted boolean not null default false,
  primary key(device,id)
);
alter table egg_secure.devices enable row level security;
alter table egg_secure.readings enable row level security;
alter table egg_secure.batches enable row level security;
revoke all on all tables in schema egg_secure from public, anon, authenticated;

create or replace function egg_secure.hash(p_token text) returns text
language sql immutable set search_path='' as $$
select case when p_token ~ '^[0-9a-f]{64}$' then encode(extensions.digest(p_token,'sha256'),'hex') end
$$;
-- Hashing credentials before insertion is an owner-only operation. No client can enroll.
create or replace function egg_secure.provision(p_writer text,p_reader text,p_pin text) returns uuid
language plpgsql security invoker set search_path='' as $$
declare d uuid;
begin
 if egg_secure.hash(p_writer) is null or egg_secure.hash(p_reader) is null or p_writer=p_reader
    or p_pin is null or p_pin !~ '^[0-9]{4}$' then raise exception 'invalid credentials'; end if;
 insert into egg_secure.devices(writer_hash,reader_hash,pin_hash)
 values(egg_secure.hash(p_writer),egg_secure.hash(p_reader),extensions.crypt(p_pin,extensions.gen_salt('bf',10)))
 returning id into d;
 return d;
end $$;

create or replace function egg_secure.pin_check(p_reader text,p_pin text) returns text
language plpgsql security invoker set search_path='' as $$
declare d egg_secure.devices;
begin
 select * into d from egg_secure.devices where reader_hash=egg_secure.hash(p_reader) for update;
 if d.id is null then return 'wrong'; end if;
 if d.pin_locked_until>now() then return 'locked'; end if;
 if p_pin ~ '^[0-9]{4}$' and extensions.crypt(p_pin,d.pin_hash)=d.pin_hash then
   update egg_secure.devices set pin_fails=0,pin_locked_until=null where id=d.id; return 'ok';
 end if;
 update egg_secure.devices set pin_fails=case when pin_fails>=4 then 0 else pin_fails+1 end,
    pin_locked_until=case when pin_fails>=4 then now()+interval '15 minutes' else pin_locked_until end where id=d.id;
 return 'wrong';
end $$;

create or replace function public.egg_secure_push(p_writer text,p_state jsonb,p_ack bigint default 0)
returns jsonb language plpgsql security definer set search_path='' as $$
declare d egg_secure.devices; filtered jsonb;
begin
 if jsonb_typeof(p_state) is distinct from 'object' or pg_column_size(p_state)>4000 or p_ack is null or p_ack<0
 or p_state->>'fw' is distinct from '3' then raise exception 'invalid report'; end if;
 -- Only the provisioned writer token can submit this device's telemetry.
 select * into d from egg_secure.devices where writer_hash=egg_secure.hash(p_writer) for update;
 if d.id is null then raise exception 'unknown device'; end if;
 if p_ack>d.cmd_id then raise exception 'invalid ack'; end if;
 filtered := p_state - 'key' - 'ip' - 'pin' - 'writer' - 'reader';
 update egg_secure.devices set state=filtered,seen_at=now(),acked_id=greatest(acked_id,p_ack) where id=d.id returning * into d;
 if not exists(select 1 from egg_secure.readings where device=d.id and at>now()-interval '290 seconds') then
   insert into egg_secure.readings(device,t,h) values(d.id,(filtered->>'t')::real,(filtered->>'h')::real);
   delete from egg_secure.readings where device=d.id and at<now()-interval '30 days';
 end if;
 if d.cmd_id>d.acked_id then
   -- Expire stale commands; the device acknowledges them without applying.
   return jsonb_build_object('cmd_id',d.cmd_id,'cmd',case when d.cmd_at>now()-interval '2 minutes' then d.cmd else null end);
 end if;
 return jsonb_build_object('cmd_id',d.cmd_id);
end $$;
create or replace function public.egg_secure_get(p_key text)
returns jsonb language sql stable security definer set search_path='' as $$
 select jsonb_build_object('state',d.state,'seen_at',d.seen_at,'now',now(),'pending',d.cmd_id>d.acked_id,
 'has_admin',true,'app',d.app,'app_updated',d.app_updated,
 'batches',coalesce((select jsonb_agg(jsonb_build_object('id',b.id,'data',b.data,'updated',b.updated) order by b.updated) from egg_secure.batches b where b.device=d.id and not b.deleted),'[]'),
 'history',coalesce((select jsonb_agg(jsonb_build_object('at',extract(epoch from r.at)::bigint,'t',r.t,'h',r.h) order by r.at) from egg_secure.readings r where r.device=d.id and r.at>now()-interval '24 hours'),'[]'))
 from egg_secure.devices d where d.reader_hash=egg_secure.hash(p_key)
$$;
create or replace function public.egg_secure_check_pin(p_key text,p_pin text) returns text
language sql security definer set search_path='' as $$ select egg_secure.pin_check(p_key,p_pin) $$;
create or replace function public.egg_secure_set_pin(p_key text,p_old text,p_new text) returns text
language plpgsql security definer set search_path='' as $$
declare result text;
begin
 if p_new is null or p_new !~ '^[0-9]{4}$' then return 'wrong'; end if;
 result:=egg_secure.pin_check(p_key,p_old);
 if result<>'ok' then return result; end if;
 update egg_secure.devices set pin_hash=extensions.crypt(p_new,extensions.gen_salt('bf',10))
 where reader_hash=egg_secure.hash(p_key);
 return 'ok';
end $$;
create or replace function public.egg_secure_admin_command(p_key text,p_pin text,p_patch jsonb) returns text
language plpgsql security definer set search_path='' as $$
declare result text;
begin
 result:=egg_secure.pin_check(p_key,p_pin);
 if result<>'ok' then return result; end if;
 if jsonb_typeof(p_patch) is distinct from 'object' or pg_column_size(p_patch)>2000 then return 'invalid'; end if;
 -- Accept only the supported actuator/settings fields. Device firmware clamps numeric bounds.
 if exists(select 1 from jsonb_object_keys(p_patch) k where k not in ('species','start','turned','t_target','h_min','h_max','lamp','fan')) then return 'invalid'; end if;
 update egg_secure.devices d set cmd=case when d.cmd_id>d.acked_id AND d.cmd_at>now()-interval '2 minutes' then d.cmd||p_patch else p_patch end,
 cmd_id=cmd_id+1,cmd_at=now() where d.reader_hash=egg_secure.hash(p_key);
 return 'ok';
end $$;
create or replace function public.egg_secure_sync(p_key text,p_pin text,p_batches jsonb,p_app jsonb default null,p_app_updated bigint default 0) returns text
language plpgsql security definer set search_path='' as $$
declare result text; d uuid; b jsonb;
begin
 result:=egg_secure.pin_check(p_key,p_pin);
 if result<>'ok' then return result; end if;
 if jsonb_typeof(p_batches) is distinct from 'array' or pg_column_size(p_batches)>60000 or jsonb_array_length(p_batches)>100 then return 'invalid'; end if;
 if p_app is not null and (jsonb_typeof(p_app) is distinct from 'object' or pg_column_size(p_app)>4000) then return 'invalid'; end if;
 select id into d from egg_secure.devices where reader_hash=egg_secure.hash(p_key);
 for b in select * from jsonb_array_elements(p_batches) loop
   insert into egg_secure.batches(device,id,data,updated,deleted) values(d,b->>'id',coalesce(b->'data','{}'),(b->>'updated')::bigint,coalesce((b->>'deleted')::bool,false))
   on conflict(device,id) do update set data=excluded.data,updated=excluded.updated,deleted=excluded.deleted where egg_secure.batches.updated<=excluded.updated;
 end loop;
 if p_app is not null then update egg_secure.devices set app=p_app,app_updated=p_app_updated where id=d and app_updated<=p_app_updated; end if;
 return 'ok';
end $$;
-- Explicit grants: only these token-gated RPCs are available to API roles.
revoke all on all functions in schema egg_secure from public, anon, authenticated;
revoke all on function public.egg_secure_push(text,jsonb,bigint), public.egg_secure_get(text), public.egg_secure_check_pin(text,text), public.egg_secure_set_pin(text,text,text), public.egg_secure_admin_command(text,text,jsonb), public.egg_secure_sync(text,text,jsonb,jsonb,bigint) from public, anon, authenticated;
grant execute on function public.egg_secure_push(text,jsonb,bigint), public.egg_secure_get(text), public.egg_secure_check_pin(text,text), public.egg_secure_set_pin(text,text,text), public.egg_secure_admin_command(text,text,jsonb), public.egg_secure_sync(text,text,jsonb,jsonb,bigint) to anon, authenticated;
commit;
