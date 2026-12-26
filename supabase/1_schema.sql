-- Camalo · base compartida (Supabase). Pegar y ejecutar completo en SQL Editor.
create table if not exists public.docs(
  path text primary key,
  data jsonb not null,
  updated_at timestamptz not null default now()
);
create table if not exists public.admins(email text primary key);
insert into public.admins(email) values ('enzotortul@gmail.com') on conflict do nothing;

alter table public.docs enable row level security;
alter table public.admins enable row level security;

create or replace function public.is_admin() returns boolean
language sql stable security definer set search_path=public as $$
  select exists(select 1 from public.admins where lower(email)=lower(coalesce(auth.jwt()->>'email','')))
$$;

create or replace function public.can_write(p text, d jsonb) returns boolean
language plpgsql stable set search_path=public as $$
declare u text := auth.uid()::text; parts text[] := string_to_array(p,'/');
begin
  if u is null then return false; end if;
  if public.is_admin() then return true; end if;
  if parts[1]='emprendedores' and array_length(parts,1)=2 then return parts[2]=u; end if;
  if parts[1]='resenas' and array_length(parts,1)=4 and parts[3]='items' then return parts[4]=u and parts[2]<>u; end if;
  if parts[1]='mensajes' and array_length(parts,1)=2 then return parts[2]=u; end if;
  if parts[1]='lugares' and array_length(parts,1)=2 then return (d->>'ownerId')=u; end if;
  return false;
end $$;

drop policy if exists docs_read on public.docs;
drop policy if exists docs_ins on public.docs;
drop policy if exists docs_upd on public.docs;
drop policy if exists docs_del on public.docs;
create policy docs_read on public.docs for select using (
  path not like 'mensajes/%' or public.is_admin() or path = 'mensajes/'||coalesce(auth.uid()::text,'-'));
create policy docs_ins on public.docs for insert with check (public.can_write(path,data));
create policy docs_upd on public.docs for update using (public.can_write(path,data)) with check (public.can_write(path,data));
create policy docs_del on public.docs for delete using (public.can_write(path,data));

alter publication supabase_realtime add table public.docs;

insert into storage.buckets(id,name,public) values('assets','assets',true) on conflict do nothing;
drop policy if exists assets_ins on storage.objects;
drop policy if exists assets_del on storage.objects;
create policy assets_ins on storage.objects for insert to authenticated
  with check (bucket_id='assets' and (storage.foldername(name))[1]=auth.uid()::text);
create policy assets_del on storage.objects for delete to authenticated
  using (bucket_id='assets' and (storage.foldername(name))[1]=auth.uid()::text);
