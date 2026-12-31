-- The whole server side of Tinystride's sync. Paste it into the SQL editor of a new Supabase
-- project and press Run. Running it again changes nothing that's already there.
--
-- Each phone keeps rows of its own: one per month of history ("2026-12") and one for the habits
-- themselves ("main"). Medicines and Cycle ("p-…") arrive already locked by the phone, and the
-- key never comes here. A phone only writes its own rows and reads the person's other phones'.

create table if not exists public.sync_files (
    user_id    uuid not null default auth.uid() references auth.users (id) on delete cascade,
    device     text not null check (device ~ '^[0-9a-z]{12}$'),
    part       text not null check (part ~ '^(p-)?(main|[0-9]{4}-[0-9]{2})$'),
    hash       text not null check (length(hash) between 1 and 64),
    body       text not null check (octet_length(body) <= 2000000),
    updated_at timestamptz not null default now(),
    primary key (user_id, device, part)
);

-- A person reaches only their own rows, whatever an app or anyone else asks for.
alter table public.sync_files enable row level security;
alter table public.sync_files force row level security;

drop policy if exists "own rows only" on public.sync_files;
create policy "own rows only" on public.sync_files
    for all to authenticated
    using (user_id = (select auth.uid()))
    with check (user_id = (select auth.uid()));

revoke all on public.sync_files from anon, authenticated, public;
grant select, insert, update, delete on public.sync_files to authenticated;

-- Room for many years of history, and no more, so one account can't fill the server.
create or replace function public.sync_files_check() returns trigger
language plpgsql set search_path = '' as $$
begin
    new.updated_at := now();
    if (select coalesce(sum(octet_length(f.body)), 0) from public.sync_files f
        where f.user_id = new.user_id and (f.device, f.part) <> (new.device, new.part))
        + octet_length(new.body) > 40000000 then
        raise exception 'sync storage is full' using errcode = '53100';
    end if;
    return new;
end $$;
drop trigger if exists sync_files_check on public.sync_files;
create trigger sync_files_check before insert or update on public.sync_files
    for each row execute function public.sync_files_check();

-- "Delete account" in the app: removes the sign-in itself, and every row goes with it.
create or replace function public.delete_my_account() returns void
language sql security definer set search_path = '' as $$
    delete from auth.users where id = auth.uid();
$$;
revoke all on function public.delete_my_account() from public, anon;
grant execute on function public.delete_my_account() to authenticated;
revoke all on function public.sync_files_check() from public, anon, authenticated;
