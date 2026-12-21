---
cwd: ..
shell: bash
---

# 02 Staying free

Checked on: 2026-12-10. The free allowance, the seven quota statements, the console path to quota policies and Oracle's refusal message are as recorded on a working Pay As You Go account between 2026-12-03 and 2026-12-09. The budget and alert were written from general knowledge and not walked through; each such place says "check this". The corrections of 2026-12-21 (the A1 numbers 2 and 12, the quota names and their scope, volume backups, the AMD quota name) were checked against Oracle's documentation; the changed statements have not been pasted into a console as written. Not yet walked through by a newcomer.

- **You need:** an Oracle account (chapter 01, step 1). The VM may exist already or come after this chapter.
- **You get:** a quota policy that makes Oracle refuse any VM or disk above the free allowance, and a budget that mails you if money is spent anyway.
- **Time:** 15 minutes.
- **Where:** the Oracle web console.

## What "Always Free" covers here

Oracle's Always Free allowance, for what this playbook uses, as it stood on 2026-12-21:

- **ARM compute (Ampere A1):** Oracle's Always Free page gives 1,500 OCPU-hours and 9,000 GB-hours of memory a month. An OCPU-hour is one OCPU running for one hour. That is enough for 2 OCPU and 12 GB running all month: a 31-day month at 2 OCPU / 12 GB is 1,488 OCPU-hours and 8,928 GB-hours, so a VM of that size uses nearly the whole allowance and leaves no room for a second ARM VM, however small, without a bill. Oracle's price list (parts B93297 and B93298) gives 3,000 OCPU-hours and 18,000 GB-hours (4 OCPU and 24 GB all month) for paid tenancies. Oracle does not settle which of the two applies to your account. This playbook therefore uses 2 OCPU and 12 GB. At 4 OCPU / 24 GB, what is above 1,500 and 9,000 may be billed at about US$0.01 an OCPU-hour and US$0.0015 a GB-hour: about US$28 for a 31-day month. Whether to raise to 4 and 24 is your decision (step 1, "If you want 4 OCPU and 24 GB").
- **Block storage:** 200 GB in total, for boot volumes and extra disks together. A 100 GB boot volume is half of it.

Oracle changes its offer from time to time. Compare these numbers with Oracle's own page before you go on: https://www.oracle.com/cloud/free/ and https://docs.oracle.com/iaas/Content/FreeTier/freetier_topic-Always_Free_Resources.htm. If they differ, use Oracle's numbers in the statements of step 1.

## Why a guard

On a free account (Free Tier), Oracle does not bill you. On a Pay As You Go account, which you may have moved to in chapter 01, the free allowance still applies, but anything above it is billed to your card, at once and without asking. One wrong click (a bigger shape, a second VM, a larger disk) is enough. A **quota policy** is a rule in your account that sets a ceiling on what may exist; Oracle refuses any launch or resize that would go over it. Set the ceiling to the free allowance, and the mistake becomes an error message instead of a bill.

On a free account the guard does no harm, and it is already in place if you upgrade later. (Whether the quota policy page is open to Free Tier accounts was not checked; it was used on a Pay As You Go account. That a free account is never billed is general knowledge: check it on https://www.oracle.com/cloud/free/faq/.)

## 1. Console step: create the quota policy

1. In the console menu, open **Governance & Administration → Tenancy Management → Quota policies**.
2. At the left, choose the **root compartment**: the one named after your account (tenancy). A **compartment** is a folder for cloud resources; a policy in the root compartment covers the whole account.
3. Choose **Create quota policy**.
4. **Name:** `free-allowance-guard`. **Description:** `Keeps compute and block storage inside the Always Free allowance; do not raise above it.`
5. **Statements:** switch to the plain text editor (if the form offers a builder) and paste:

```text {"ignore":"true"}
zero compute-core quotas in tenancy
zero compute-memory quotas in tenancy
set compute-core quota standard-a1-core-count to 2 in tenancy
set compute-memory quota standard-a1-memory-count to 12 in tenancy
set compute-core quota standard-a1-core-regional-count to 2 in tenancy
set compute-memory quota standard-a1-memory-regional-count to 12 in tenancy
set block-storage quota total-storage-gb to 200 in tenancy
```

6. Create.

What each line does:

- The two `zero` lines set the ceiling of **every** compute shape, processor cores and memory, to zero. On their own they would forbid every VM.
- The four `set` lines then allow the ARM shape (A1) again, up to 2 OCPU and 12 GB of memory in total: the free allowance as Oracle's Always Free page gives it. `standard-a1-core-count` and `standard-a1-memory-count` are on Oracle's compute quota reference (https://docs.oracle.com/iaas/Content/Quotas/Concepts/resourcequotas_topic-Compute_Quotas.htm), which gives the availability domain as their scope. The two `-regional-count` names are not on that page; Oracle's console accepted them on 2026-12-03, and the guard keeps them as a second cap.
- The last line caps the size of boot volumes and extra disks together at 200 GB. `total-storage-gb` is on Oracle's block volume quota reference (https://docs.oracle.com/iaas/Content/Quotas/Concepts/resourcequotas_topic-Block_Volume_Quotas.htm), which gives the availability domain as its scope. Volume backups are not capped by this policy: they have their own quota, `backup-count`, which the policy does not set.

**What `in tenancy` covers.** Oracle's pages disagree on whether a line ending in `in tenancy` caps the whole tenancy or each availability domain (and, for a regional counter, each region). The section "Scope" of https://docs.oracle.com/iaas/Content/Quotas/Concepts/quota_policy_syntax.htm says each availability domain; https://docs.oracle.com/iaas/Content/Quotas/Concepts/sample_quotas.htm says the whole tenancy. If the first page is right, in a home region with three availability domains the 200 GB line may allow 600 GB, and the A1 lines their numbers in each of the three. A region with one availability domain is not affected. The regions page of chapter 01, step 1, lists how many your region has.

A VM made as in chapter 01 fits under these numbers, so it keeps running, or can still be created if you have none yet. Do not raise any of them: above them, usage may be billed.

**If you want 4 OCPU and 24 GB.** That is your decision, not the playbook's. It means accepting that the part above 1,500 OCPU-hours and 9,000 GB-hours a month may be billed (about US$28 for a 31-day month, "What Always Free covers here"). If you decide so, change `2` to `4` and `12` to `24` in the four A1 lines, and nothing else; then resize the VM (chapter 01, step 5). Watch **Cost analysis** (step 3) for a compute cost line in the month after.

The `zero` lines also block the small AMD shapes that Oracle offers on the free allowance as well. That is on purpose: the guard allows exactly one kind of VM. If you want the AMD ones too, you have to add `set` lines for them yourself. Oracle's compute quota reference (link above) names `standard-e2-micro-core-count`, in the `compute-core` family, for the AMD shape `VM.Standard.E2.1.Micro`, and lists no memory quota for that shape. Check its limits on the Always Free page above.

## 2. Console step: read the guard back

Open **Governance & Administration → Tenancy Management → Quota policies** again, in the root compartment, and open `free-allowance-guard`. Check that its statements are the seven lines of step 1, exactly as written there.

On a working account the guard did its job: its VM could only be resized above the old ceiling after the quota policy had been raised. Oracle answers a launch or a resize above the ceiling with

```text {"ignore":"true"}
API Error: the following compartment quotas were exceeded
```

followed by the name of the quota.

## 3. Console step: a budget with an alert e-mail

The quota policy only covers compute and block storage. A **budget** is a second line of defence: it watches the money spent in the whole account and mails you when it passes an amount you choose. It does not stop anything; it only tells you.

1. Open **Billing & Cost Management → Budgets** and choose **Create budget**.
2. **Target:** the root compartment. **Schedule:** monthly. **Amount:** the smallest your currency allows, for example `1`.
3. **Alert rule:** on **actual** spend, when it goes above a small share of the amount (for example 1 percent). **E-mail:** your own address (for example `you@example.com`, the same as `ACCESS_EMAIL` in `my.env` if you like).
4. Create.

Also look at **Billing & Cost Management → Cost analysis** once a month until the bill has been zero twice in a row.

This whole step is general knowledge of Oracle's console and was not walked through. Check it on https://docs.oracle.com/iaas/Content/Billing/Concepts/budgetsoverview.htm.

## What the guard does not cover

- Only compute (cores and memory) and the size of block and boot volumes are capped. Volume backups are not (step 1). Every other service is not limited by these seven statements: object storage, databases, load balancers, outgoing network traffic above the free amount, and anything else. This playbook uses none of them; if you try one, read its free limits first.
- It does not change what your VM does inside. A VM that runs all month at the full size is still inside the allowance; that is what the numbers are for.
- The budget e-mail arrives after money has been spent, not before.

## Undo

On **Governance & Administration → Tenancy Management → Quota policies**, open `free-allowance-guard` and delete it. Delete the budget on **Billing & Cost Management → Budgets**.

Think twice before deleting the policy on a Pay As You Go account: without it, nothing stops a launch or a resize that is billed. If you need a different size, change the numbers in the statements instead, and keep them inside the free allowance.

## Next

`playbook/03-first-login-baseline.md`: updates, swap, time zone and packages on the VM.
