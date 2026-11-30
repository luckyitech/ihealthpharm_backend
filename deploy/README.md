# Deploying to the Doc Pharma Server PC (Git method)

How the PC runs (checked 30 Nov 2026):

- Staff use **Tomcat on port 8080**: frontend in `webapps\ROOT`, backend `webapps\ihealthpharmservice.war`.
  The frontend calls the relative `/ihealthpharmservice/`.
- Tomcat is started by `START_IHEALTH.bat` on the Desktop. It sets the secrets and points the backend at
  `H:\Ihealthpharm\JavaCode\application.properties`. `bin\setenv.bat` sets the temp folder (receipt printing).
  **None of these live in Git and none are touched by these scripts.**
- Java 8 (`C:\Program Files\Java\jdk1.8.0_301`): the backend is built on the PC with it.
- Clones: `H:\Ihealthpharm\src\ihealthpharm_backend` and `H:\Ihealthpharm\src\ihealthpharm_frontend`,
  branch `deployment`. **Never edit files in the clones** - `git-deploy.ps1` refuses to pull over local edits.
- The frontend is not built on the PC: the frontend repo carries the built `frontend/dist/angular`
  (rebuild and commit it with every frontend change, with the relative API address).

## A release

Paste each line into PowerShell on the PC (`$d` first):

```powershell
$d = 'H:\Ihealthpharm\src\ihealthpharm_backend\deploy'
powershell -ExecutionPolicy Bypass -File $d\git-deploy.ps1 -Check      # what is new on GitHub; changes nothing
powershell -ExecutionPolicy Bypass -File $d\git-deploy.ps1             # pull, build WAR (JDK 8), stage release folder
powershell -ExecutionPolicy Bypass -File $d\migrate.ps1                # migration status (read-only)
powershell -ExecutionPolicy Bypass -File $d\migrate.ps1 -Up -DryRun    # what would run (read-only)
powershell -ExecutionPolicy Bypass -File $d\migrate.ps1 -Up            # apply; type/paste MIGRATE when asked
powershell -ExecutionPolicy Bypass -File $d\tomcat-deploy.ps1 -Check   # checks the staged release; changes nothing
powershell -ExecutionPolicy Bypass -File $d\tomcat-deploy.ps1          # CLOSING TIME: backup, stop, swap, start, wait
```

Then by hand: **Ctrl+Shift+R**, sign in, test sale, sales receipt, Receipts-screen receipt, a report download.

## Rollback

```powershell
powershell -ExecutionPolicy Bypass -File $d\tomcat-rollback.ps1 -List   # rollback points
powershell -ExecutionPolicy Bypass -File $d\tomcat-rollback.ps1         # newest backup (the one the last deploy made)
```

Migrations are never undone: they only add tables/columns and older builds ignore them.

## Rules

- Migrations: add the `.sql` to `backend/database` and append its name to `migrations.order`
  (prefix `!` if a person must run it). Never edit or reorder a line already applied somewhere.
- Never rotate the JWT key without deploying the matching build at the same time.
- Do not click inside the Tomcat console window (it freezes the app).
- Logs: `H:\Ihealthpharm\deploy-logs\`. Backups: `H:\Ihealthpharm\backups\`.
