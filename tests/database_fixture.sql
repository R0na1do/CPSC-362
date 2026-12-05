-- Disposable PostgreSQL fixture only. Never apply this file to a live project.
create role anon;
create role authenticated;
create schema auth;
create table auth.users (id uuid primary key);
create function auth.uid() returns uuid
language sql stable as $$
    select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid;
$$;
grant usage on schema auth to anon, authenticated;

create table public."Games" (
    id uuid primary key default gen_random_uuid(),
    room_code text not null unique,
    created_at timestamptz not null default now(),
    status text not null default 'waiting',
    board jsonb not null default '["","","","","","","","",""]',
    x_moves jsonb not null default '[]',
    o_moves jsonb not null default '[]',
    turn text not null default 'x',
    winner text,
    move_count integer not null default 0
);
