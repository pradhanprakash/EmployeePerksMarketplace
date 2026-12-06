# fix/staging-member-email-hash: keep a hash of member email

## What changed and why

`feature/staging` dropped the member email from `stg_members_cdc` because it is PII and no model needs
it. Maya decided members should stay matchable on email without the address being stored in a modelled
layer, so staging now carries `email_hash` instead.

- New macro `hash_email`: `md5(lower(trim(email)))`. Cleaning first means `' Ana.Khan@E017.example.com '`
  and `ana.khan@e017.example.com` hash alike (raw emails have stray spaces and mixed case).
- `+N` aliases (`uma.khan2793+7@...`) are **not** stripped: to the source system they are different
  addresses, and stripping them would be a matching rule rather than cleaning.
- `stg_members_cdc.email_hash`, documented, with `not_null` and a format test (32 hex characters).

## How it was tested

- Fresh warehouse, `load-1` then `dbt build`, `load-2` then `dbt build` (whole project, no
  `--full-refresh`): no errors; the only warning after batch 2 is the expected `offer_id` not-null on
  `stg_click_events`.
- No hash is shared by two members (5,395 distinct hashes for 3,200 members; members change address).

## What a reviewer should look at closely

- md5 without a salt can be reversed by guessing likely addresses. Fine for a take-home; in production
  this would be a salted hash (or a Snowflake masking policy on the raw column) with the salt in a secret.

## Left for later

- Nothing reads `email_hash` yet.
