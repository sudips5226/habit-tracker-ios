# The sync server

`setup.sql` is everything in the database. A later change goes in a new file next to it.
Settings that aren't in the database, for the project `tinystride` (pkysvchjkppluyhifpyv):

| Where | Setting | Value |
|---|---|---|
| Google Cloud, Clients | Web application, authorised redirect URI | `https://pkysvchjkppluyhifpyv.supabase.co/auth/v1/callback` |
| Google Cloud, Audience | External, published | (in testing, sign-ins end after 7 days) |
| Supabase, Authentication, Sign In / Providers | Google | on, with that client's ID and secret |
| | Apple | on, Client IDs `app.tinystride`, no secret |
| | Email | off |
| Supabase, Authentication, URL Configuration | Redirect URLs | `app.tinystride://signed-in` |
| Apple, Identifiers, `app.tinystride` | Sign in with Apple | ticked |

The Google client secret lives only in Supabase. `python3 test/real.py` asks the real project which
sign-ins are on and checks that it turns strangers away; the core tests on GitHub run it too.

`test/start.sh` starts a copy on this computer with Docker, `test/check.py` tries to break in.
