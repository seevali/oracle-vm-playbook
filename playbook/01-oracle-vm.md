---
cwd: ..
shell: bash
---

# 01 The Oracle account and the free VM

Checked on: 2026-12-10. What the VM is (image, shape, sizes, login user, the public address that can change, the default network rules other than SSH) is as recorded on a working VM of this kind between 2026-12-03 and 2026-12-09. The console paths, the sign-up and the SSH rule of the default network were written from general knowledge and not walked through; each such place says "check this". The corrections of 2026-12-21 (the default size of 2 OCPU and 12 GB, and the example output of step 8) were checked against Oracle's documentation; the changed step has not been run on a VM as written. Not yet walked through by a newcomer.

- **You need:** chapter 00 done (`my.env` exists), a payment card, an e-mail address.
- **You get:** an Oracle Cloud account, a network, one Always Free ARM VM running Ubuntu 24.04, an SSH key for it, and the command `ssh myvm` (your value of `VM`) working from the laptop.
- **Time:** 45 minutes, plus the wait for Oracle's account check.
- **Where:** the Oracle web console and the laptop.

A few words first. **OCI** (Oracle Cloud Infrastructure) is the name of Oracle's cloud. An **instance** is what OCI calls a virtual machine. A **shape** is its size and processor type. **OCPU** is Oracle's unit of processor: on the ARM shape used here, one OCPU shows up in the VM as one processor core. A **VCN** (virtual cloud network) is your private network in OCI, and a **subnet** is a part of it; a **public** subnet is one whose machines can have an internet address.

## 1. Console step: create the account

1. Open https://www.oracle.com/cloud/free/ and choose to start for free. Give your name, e-mail address and country, confirm the e-mail, then give an address and the payment card for the identity check.
2. **Home region.** The form asks for a home region: the data centre where your account lives and where free ARM VMs can run. **It cannot be changed later.** Pick one close to you. Free ARM capacity differs from region to region and from week to week; a busy region can refuse new free ARM VMs for a while (see step 5). Check the list of regions and what each offers on https://docs.oracle.com/iaas/Content/General/Concepts/regions.htm.
3. Wait for the mail that says the account is ready (from minutes to a few hours), then sign in at https://cloud.oracle.com with the account name ("cloud account name" or "tenancy") you chose.
4. Turn on two-factor sign-in if the console offers it at first sign-in. Your account can create things that cost money; a password alone is weak protection for that.

The sign-up form and its order were written from general knowledge; check them on https://docs.oracle.com/iaas/Content/GSG/Tasks/signingup.htm.

## 2. Cell: create the SSH key

SSH logs you in with a **key pair**: a private key that stays on the laptop and a public key that you give to the VM. This cell creates a new pair at the path `SSH_KEY` from `my.env`, and never overwrites an existing one.

```sh {"name":"laptop-create-ssh-key","interactive":"true"}
. ./my.env
if [ -e "$SSH_KEY" ]; then
  echo "key already exists, left as it is: $SSH_KEY"
else
  mkdir -p "$(dirname "$SSH_KEY")" && chmod 700 "$(dirname "$SSH_KEY")"
  ssh-keygen -t ed25519 -f "$SSH_KEY" -C "oracle-vm-playbook"
  echo "created: $SSH_KEY (private, stays here) and $SSH_KEY.pub (public, goes to the VM)"
fi
```

`ssh-keygen` asks for a **passphrase**, a password that protects the private key file. A passphrase is safer. If you set one, load the key into the SSH agent (a small program that holds unlocked keys) before running cells that reach the VM, because those cells run SSH in a mode that cannot ask questions: `ssh-add "$SSH_KEY"` after `. ./my.env`. On WSL and some Linux systems no agent is running; start one in that terminal with `eval "$(ssh-agent -s)"` first. An agent started this way is known only to that terminal: Runme cells and other terminals do not see it, and their ssh fails with `Permission denied (publickey)`. Then run the cells by pasting them into that same terminal (the way without Runme). Starting the agent from your shell profile before VS Code opens may let Runme cells see it; that was not walked through for this playbook. If you leave the passphrase empty, anyone who gets a copy of the file can log in to your VM.

## 3. Cell: show the public key

```sh {"name":"laptop-show-public-key"}
. ./my.env
cat "$SSH_KEY.pub"
```

You will paste this one line (it starts with `ssh-ed25519`) in step 5. It is the public half; it is safe to show. Never paste the file without `.pub`.

## 4. Console step: the network

The VM needs a VCN with a public subnet and a way out to the internet. The console has a wizard that creates all of it.

1. In the console menu, open **Networking → Virtual cloud networks**. Make sure the region at the top of the page is your home region.
2. Choose **Start VCN Wizard**, then **Create VCN with Internet Connectivity**.
3. Give it a name (for example `vm-network`). Keep the suggested address ranges (such as `10.0.0.0/16` for the VCN and `10.0.0.0/24` for the public subnet); they are private ranges inside your VCN only.
4. Create it. The wizard makes the VCN, a public and a private subnet, an internet gateway (the VCN's door to the internet), route tables and a **security list** (the firewall rules of a subnet).

What the default security list allows: incoming SSH (TCP port 22) from anywhere, a few ICMP messages (the "unreachable" and "fragmentation needed" messages that networks need to work: ICMP types 3 and 4 from anywhere, type 3 from inside the VCN), and all outgoing traffic. The ICMP rules and the outgoing rule are as recorded on a working VM; that port 22 is open by default is general knowledge, check it on https://docs.oracle.com/iaas/Content/Network/Concepts/securitylists.htm (section on the default security list).

**Port 22 stays open until chapter 04.** You need it for the first login. Chapter 04 moves SSH into the Cloudflare Tunnel, and only then removes this rule, so that nothing on the VM can be reached from the internet. Outgoing traffic must stay allowed: the tunnel is an outgoing connection.

You can also let the instance form in step 5 create a new VCN for you; then check afterwards that its subnet is public.

## 5. Console step: create the instance

1. Open **Compute → Instances** and choose **Create instance**.
2. **Name:** something you recognise, for example `myvm`.
3. **Placement:** keep the suggested availability domain (one of the data centre buildings of the region). If the launch fails for lack of capacity, try another one here.
4. **Image:** choose **Change image → Ubuntu**, then **Canonical Ubuntu 24.04 Minimal** for **aarch64** (ARM). Its full name looks like `Canonical-Ubuntu-24.04-Minimal-aarch64-<date>`. "Minimal" is Ubuntu with fewer packages pre-installed; chapter 03 adds what is needed. aarch64 is required: the free shape has ARM processors.
5. **Shape:** choose **Change shape → Ampere → `VM.Standard.A1.Flex`** (look for the label "Always Free-eligible"). Set **OCPUs** to `2` and **memory** to `12` GB. Oracle's Always Free page gives 1,500 OCPU-hours and 9,000 GB-hours a month, enough for 2 OCPU and 12 GB running all month; its price list gives 3,000 and 18,000 (4 OCPU and 24 GB) for paid tenancies, and Oracle does not settle which applies (chapter 02, "What Always Free covers here"). 4 OCPU / 24 GB may be billed above the smaller allowance, at about US$0.01 an OCPU-hour and US$0.0015 a GB-hour. Choosing it is your decision; chapter 02's guard then needs the same numbers. The size can be changed later (instance → Edit → shape), which restarts the VM.
6. **Networking:** select the VCN from step 4 and its **public** subnet. Make sure **Assign a public IPv4 address** is on.
7. **Add SSH keys:** choose to paste a public key, and paste the line from step 3. Do not let the console generate a key for you: the playbook uses the key you just made. If the form refuses an `ssh-ed25519` key, make an RSA key instead (after `. ./my.env`: `rm "$SSH_KEY" "$SSH_KEY.pub"` deletes the ed25519 pair, then `ssh-keygen -t rsa -b 4096 -f "$SSH_KEY"`) and paste that; check the accepted key types on https://docs.oracle.com/iaas/Content/Compute/Tasks/managingkeypairs.htm.
8. **Boot volume:** the disk the VM starts from. Choose **Specify a custom boot volume size** and give it, for example, 100 GB. The free allowance has 200 GB of block storage in total, and every boot volume and every extra disk counts against it, so 100 GB leaves room for 100 GB more. The default size is smaller (around 50 GB); that is fine too if you need less.
9. Create. After a minute or two the state turns **Running**.

**If the launch fails with "Out of capacity"** (or "out of host capacity"): the region has no free ARM machines to hand out at that moment. Try another availability domain, try again later, or try a smaller size. Many people find that moving the account to the paid plan, **Pay As You Go**, ends these failures; that is general knowledge, not something Oracle promises, check it on https://www.oracle.com/cloud/free/faq/. A Pay As You Go account keeps the same free allowance; what changes is that anything above it is billed to your card, which is why chapter 02 sets up a guard right after this chapter. A second reason, not checked against Oracle's pages (check it on the same page): Oracle may reclaim idle instances on Always Free accounts, while on Pay As You Go that rule does not apply, but anything above the free limits is billed. If you upgrade, do chapter 02 before you create anything else; it needs no VM. Then come back to this step and create the instance. The upgrade is under **Billing & Cost Management → Upgrade and Manage Payment** (general knowledge, check the path on https://docs.oracle.com/iaas/Content/Billing/Tasks/changingpaymentmethod.htm).

The console paths and the names of the fields in this step were written from general knowledge; check them on https://docs.oracle.com/iaas/Content/Compute/Tasks/launchinginstance.htm.

## 6. Edit: put the address into `my.env`

Open the instance's page in the console. Under **Instance access** (or **Primary VNIC**) you find the **Public IP address**, four numbers such as `203.0.113.10`. Open `my.env` and replace the example value of `VM_PUBLIC_IP` with it.

This address is **ephemeral**: it can change when the instance is stopped and started again (a resize, which restarts the VM, kept it on a working VM). If it changes before chapter 04 is done, put the new one into `my.env` and run steps 7 and 8 again. After chapter 04 nothing depends on it: SSH then goes through the tunnel by name.

## 7. Cell: write the two SSH entries

Two entries in the laptop's SSH configuration (`~/.ssh/config`) let you type `ssh myvm` instead of the address, user and key each time. Both point straight at the public address for now:

- `<VM>-direct` (for example `myvm-direct`): the direct way. It stays as it is after chapter 04, for emergencies while port 22 is still open.
- `<VM>` (for example `myvm`): the name every later cell uses. Chapter 04 replaces it with an entry that goes through the tunnel.

The helper `scripts/ssh-config-block.sh` writes each entry between two marker lines and touches nothing else in the file. Before every change it keeps a copy of your file: the first as `~/.ssh/config.before-oracle-vm-playbook`, each later one with a date added to that name. No copy is overwritten, so they add up; delete old ones when you no longer need them.

`StrictHostKeyChecking accept-new` makes SSH remember the VM's identity (its host key) at the first connection without asking, and refuse later if it ever changes. Asking is not possible in the cells, and the VM was created minutes ago by you.

```sh {"name":"laptop-ssh-config-direct"}
. ./my.env
if [ "$VM_PUBLIC_IP" = 203.0.113.10 ]; then
  echo "VM_PUBLIC_IP is still the example value; do step 6 first"
else
  printf 'Host %s-direct\n  HostName %s\n  User %s\n  IdentityFile %s\n  IdentitiesOnly yes\n  StrictHostKeyChecking accept-new\n' \
    "$VM" "$VM_PUBLIC_IP" "$VM_USER" "$SSH_KEY" | bash scripts/ssh-config-block.sh set direct
fi
```

```sh {"name":"laptop-ssh-config-main"}
. ./my.env
if [ "$VM_PUBLIC_IP" = 203.0.113.10 ]; then
  echo "VM_PUBLIC_IP is still the example value; do step 6 first"
else
  printf 'Host %s\n  HostName %s\n  User %s\n  IdentityFile %s\n  IdentitiesOnly yes\n  StrictHostKeyChecking accept-new\n' \
    "$VM" "$VM_PUBLIC_IP" "$VM_USER" "$SSH_KEY" | bash scripts/ssh-config-block.sh set main
fi
```

Each cell prints `changed` when it wrote something, or `ok ... nothing changed` when the entry was already right.

## 8. Verify: log in

```sh {"name":"vm-verify-first-login"}
. ./my.env
timeout 60 ssh -o BatchMode=yes "$VM" 'uname -m; lsb_release -ds 2>/dev/null || (. /etc/os-release; echo "$PRETTY_NAME"); nproc; free -g | sed -n 2p'
```

**Expect:** four lines, for example:

```text {"ignore":"true"}
aarch64
Ubuntu 24.04.5 LTS
2
Mem:              11           0          10           0           0          11
```

`aarch64` is the ARM processor; the second line is Ubuntu 24.04 (the last digit grows with updates); the third is the number of OCPUs you chose; the fourth starts with the memory in GB, a little below what you chose (12 GB shows as 11), because the system keeps some for itself.

**If not:**

- `Permission denied (publickey)`: **wrong key** or **wrong user**. The key pasted in step 5 must be the `.pub` of the file in `SSH_KEY` (compare `cat "$SSH_KEY.pub"` with the key on the instance's page). `VM_USER` must be `ubuntu` for Ubuntu images. If you set a passphrase, load the key first (`ssh-add "$SSH_KEY"`) in an agent the cells can see (step 2).
- `Connection timed out` or the cell stops after 60 seconds with no output: **port 22 not reachable**. Check that the instance is Running, that it has a public address, that its subnet is the public one, and that the subnet's security list has the rule for TCP port 22.
- `Connection refused`: the VM is still starting. Wait two minutes and run the cell again.
- `Host key verification failed` or `REMOTE HOST IDENTIFICATION HAS CHANGED`: the address was used before by another machine you connected to. Remove the old entry with `ssh-keygen -R <the address>` and run the cell again.
- It worked yesterday and now times out: **the address changed** (the instance was stopped and started). Read the new one from the console, put it into `my.env`, run step 7 again.
- `timeout: command not found`: see chapter 00, step 1.
- Something in your own `~/.ssh/config` above the playbook's entries (for example a `Host *` section with another `User` or `IdentityFile`) wins over them, because SSH takes the first value it finds. After `. ./my.env`, `ssh -G "$VM" | grep -E '^(hostname|user|identityfile) '` shows what SSH will really use.

## Undo

1. **The instance:** on its page, **Terminate** (under **Actions** or **More actions**). The dialog offers to delete the boot volume as well; if you keep it, it stays in **Block Storage → Boot Volumes** and goes on counting against the 200 GB until you delete it there.
2. **The network:** the VCN, its subnets, internet gateway, route tables and security list stay after the instance is gone. To remove them, open the VCN and delete it; the console offers to delete what is inside it too. Check on https://docs.oracle.com/iaas/Content/Network/Tasks/managingVCNs.htm.
3. **The SSH entries on the laptop:** `bash scripts/ssh-config-block.sh remove direct` and `bash scripts/ssh-config-block.sh remove main`. The copy `~/.ssh/config.before-oracle-vm-playbook` is your file as it was before the first change.
4. **The key:** delete `SSH_KEY` and `SSH_KEY.pub` if you made them only for this VM.
5. **The account** itself is closed through Oracle's support pages, not through this playbook.

## Next

`playbook/02-staying-free.md`: the guard that keeps the account inside the free allowance. Do it now, before anything else, and right away if you moved to Pay As You Go.
