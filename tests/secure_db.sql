\set ON_ERROR_STOP on
-- Disposable database only (never production).
select egg_secure.provision(repeat('a',64),repeat('b',64),'1234');
select egg_secure.provision(repeat('c',64),repeat('d',64),'5678');
set role anon;
do $$
begin
 if public.egg_secure_get(repeat('a',64)) is not null then raise exception 'writer can read'; end if;
 if public.egg_secure_get(repeat('e',64)) is not null then raise exception 'unregistered reader can read'; end if;
 begin
   perform public.egg_secure_push(repeat('b',64),'{"fw":3,"t":37,"h":52}',0);
   raise exception 'reader push accepted';
 exception when others then
   if sqlerrm='reader push accepted' then raise; end if;
 end;
 if public.egg_secure_admin_command(repeat('b',64),'0000','{"lamp":"on"}')<>'wrong' then raise exception 'wrong pin'; end if;
 if public.egg_secure_admin_command(repeat('b',64),'1234','{"lamp":"auto"}')<>'ok' then raise exception 'valid admin'; end if;
 if public.egg_secure_push(repeat('a',64),'{"fw":3,"t":37,"h":52,"key":"should_not_return"}',0)->'cmd'->>'lamp'<>'auto' then raise exception 'command missing'; end if;
 if public.egg_secure_get(repeat('d',64))->'state'->>'t' is not null then raise exception 'cross device state'; end if;
 if public.egg_secure_get(repeat('b',64))->'state'->>'key' is not null then raise exception 'telemetry secret returned'; end if;
 if public.egg_secure_sync(repeat('b',64),'1234','[{"id":"test-1","data":{"name":"sample"},"updated":1}]',null,0)<>'ok' then raise exception 'sync rejected'; end if;
 if jsonb_array_length(public.egg_secure_get(repeat('b',64))->'batches')<>1 then raise exception 'batch missing'; end if;
 if jsonb_array_length(public.egg_secure_get(repeat('d',64))->'batches')<>0 then raise exception 'cross device batch'; end if;
 for i in 1..5 loop
   if public.egg_secure_admin_command(repeat('b',64),'0000','{"lamp":"on"}')<>'wrong' then raise exception 'unexpected failure counter'; end if;
 end loop;
 if public.egg_secure_check_pin(repeat('b',64),'1234')<>'locked' then raise exception 'lockout not enforced'; end if;
 if has_schema_privilege('anon','egg_secure','USAGE') then raise exception 'schema exposed'; end if;
end $$;
reset role;
