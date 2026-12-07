# Runbook — deploy to Azure

Target: one Linux VM from the 12-month free allowance, Docker Compose, Caddy for TLS, SQLite on the VM disk.
Everything below runs in **Azure Cloud Shell** (the `>_` icon in the portal), which already has `az` installed
and authenticated — nothing to install locally.

## 1. What this actually costs
The free account is not Oracle's Always Free: it is a credit plus a 12-month allowance, and some pieces are
never free.

| Item | Cost |
|---|---|
| VM: `B1s`, `B2pts_v2` (Arm) or `B2ats_v2` (AMD) | 750 h/month free for **12 months** — enough for one always-on VM |
| Standard public IPv4 | **not free**: $0.005/hour, about **$3.65/month** (eastus, per Azure's Retail Prices API). Basic SKU was retired 30 Sept 2025, so there is no cheaper tier |
| Managed OS disk | metered; a 30 GB Standard SSD is a couple of dollars a month |
| Outbound data | metered, small for a demo |

The $200 credit covers all of it for the first 30 days. After that expect roughly $6-7/month.

Two things make the public IP unavoidable rather than optional. The free `cloudapp.azure.com` name is a property of
the public IP resource - the label maps to that address, so there is no hostname without it. And Azure retired
default outbound access for new virtual networks in September 2025, so a VM with no public IP has no route out at
all: `apt-get update` and `docker pull` both fail. The alternatives (NAT Gateway, load balancer outbound rules)
cost several times more. Public IPv6 is free, but an IPv6-only demo is unreachable from most corporate networks.

**The deadline that matters:** you must move the account to pay-as-you-go within 30 days (or when the credit
runs out, whichever comes first) or Azure **disables the account and its services** — which takes the demo
offline. Moving to pay-as-you-go keeps the 12-month free VM allowance.

## 2. Create the VM (once)
Pick names first. `DNS` must be globally unique within the region; it becomes
`<DNS>.<region>.cloudapp.azure.com`, a publicly resolvable name Azure gives you for free, so Let's Encrypt can
issue a certificate without you owning a domain.
```bash
RG=pdf-demo-rg
LOC=eastus
VM=pdf-demo
DNS=pdfdemo-$RANDOM          # must be unique in the region

az group create -n "$RG" -l "$LOC"
```

`B2pts_v2` is Ampere Arm, so it needs the **arm64** image — the plain `Ubuntu2404` alias is x64 and will fail
on an Arm size. Confirm the current URN before using it:
```bash
az vm image list --publisher Canonical --offer ubuntu-24_04-lts --all -o table | grep -i arm64
```
```bash
az vm create \
  --resource-group "$RG" --name "$VM" \
  --size Standard_B2pts_v2 \
  --image Canonical:ubuntu-24_04-lts:server-arm64:latest \
  --admin-username azureuser \
  --generate-ssh-keys \
  --public-ip-sku Standard \
  --public-ip-address-dns-name "$DNS" \
  --os-disk-size-gb 30
```
For an x86 free size instead, use `--size Standard_B2ats_v2` (or `Standard_B1s`) with
`--image Canonical:ubuntu-24_04-lts:server:latest`. Both architectures are in the published image index, so
the app itself is identical either way.

## 3. Open 80 and 443
The Network Security Group is the only firewall in front of the VM; Azure's Ubuntu images do not add local
rules of their own (unlike Oracle's).
```bash
az vm open-port -g "$RG" -n "$VM" --port 80  --priority 1001
az vm open-port -g "$RG" -n "$VM" --port 443 --priority 1002

az vm show -d -g "$RG" -n "$VM" --query fqdns -o tsv     # the hostname for the Caddyfile
```

## 4. Prepare the VM (once)
```bash
ssh azureuser@$(az vm show -d -g "$RG" -n "$VM" --query fqdns -o tsv)
git clone https://github.com/medaamarnadh/pdf-template-service.git
bash pdf-template-service/deploy/azure/setup.sh
exit     # then ssh back in, to pick up the docker group
```
`setup.sh` installs Docker, enables unattended security upgrades, and adds 2 GB of swap. The swap matters:
every size in the free allowance has 1 GiB of RAM, and a PDF render spike without swap gets the container
OOM-killed rather than merely slowed.

## 5. Deploy
```bash
cd ~/pdf-template-service
cp deploy/azure/docker-compose.yml deploy/azure/Caddyfile .
echo "JWT_KEY=$(openssl rand -base64 48)" > .env                 # token signing key, keep private
sed -i "s/pdf-demo.eastus.cloudapp.azure.com/<the FQDN from step 3>/" Caddyfile
docker compose pull
# The image runs as a non-root user, and Docker creates a missing bind-mount source owned by root.
# Without this chown SQLite fails at startup with "unable to open database file" and the container
# restart-loops behind a 502. Read the uid from the image rather than hardcoding it.
mkdir -p data
APPUID=$(docker run --rm --entrypoint sh ghcr.io/medaamarnadh/pdf-template-service:latest -c 'id -u')
sudo chown -R "$APPUID":"$APPUID" data
docker compose up -d
docker compose logs -f pdf-engine        # wait for "Now listening"
```
Then open `https://<fqdn>/` for the portal and `https://<fqdn>/docs` for the API reference. Caddy fetches the
certificate on the first HTTPS request, so the very first load can take a few seconds.

Sign in with the seeded demo account (`demo@example.com`); the bootstrap password is in
`src/PdfFill.Api/Data/seed-users.sql`.

## 6. Demo mode and resetting data
`Demo__Enabled: "true"` is already set in the Azure compose file: the shared account skips the forced password
rotation and `auth/change-password` answers `403 demo_disabled`, so one visitor cannot lock out the next.

It does not make anything else read-only — a visitor can still delete applications, templates and keys. Reset
on a schedule so the demo stays presentable. Add `Database__RecreateOnStartup: "true"` to the compose
environment and restart nightly:
```bash
0 4 * * * cd ~/pdf-template-service && docker compose restart pdf-engine
```
With `RecreateOnStartup` true every restart wipes the database, so never use it on a deployment whose data
matters.

## 7. Updating to a new release
```bash
cd ~/pdf-template-service && docker compose pull && docker compose up -d
```
Or pin a tag (`:v0.1.0`) in the compose file for controlled upgrades, and roll back by pinning the previous one.

## 8. Operations
| Task | Command |
|---|---|
| Logs | `docker compose logs -f pdf-engine` |
| Restart | `docker compose restart pdf-engine` |
| Memory headroom | `free -h` and `docker stats --no-stream` |
| Disk usage | `du -sh data` |
| Renew TLS | automatic (Caddy) |
| Stop compute billing | `az vm deallocate -g "$RG" -n "$VM"` (stopping from inside the guest still bills; the static IP and disk bill even deallocated) |
| Tear it all down | `az group delete -n "$RG" --yes` |

`az vm deallocate` is the one to know: a VM shut down from inside the guest keeps billing, while deallocating
releases the compute. The public IP and disk still bill while deallocated.

## 9. Security notes
- Only 22, 80 and 443 are open, and the API is reachable only through Caddy.
- SSH key auth only; `--generate-ssh-keys` put the key in `~/.ssh` in Cloud Shell, so keep that or download it.
- `Docs__ExposeInternal` stays `false`, so management endpoints are not in the public reference.
- Consider restricting SSH to your own address: `az network nsg rule update` on the `default-allow-ssh` rule
  with `--source-address-prefixes <your-ip>/32`.
