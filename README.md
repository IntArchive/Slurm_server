# How could I create a simulated slurm server to practices Slurm Administrator?
---
## Instruction 

To install this simulated cluster. Please clone this repo first and then `chmod` to allow execution permission for the file `install.sh`
```bash
git clone https://github.com/IntArchive/Slurm_server.git
chmod +x install.sh 
./install.sh
```

---

## Explanation of `install.sh` 

This Bash script automates the deployment of a **single-node Slurm cluster** inside a Google Colab environment. Its purpose is to provide a lightweight, local practice ground for learning Slurm (a popular HPC workload manager) without requiring access to a real multi-node supercomputer.

Below is a step-by-step explanation of what the script does, why each part is necessary, and how you can use the resulting setup.

---

### Script Header & Safety Settings

```bash
#!/bin/bash
set -e
export DEBIAN_FRONTEND=noninteractive
```
- `#!/bin/bash` defines the interpreter.
- `set -e` ensures the script stops immediately if any command fails—preventing a broken half-setup.
- `DEBIAN_FRONTEND=noninteractive` suppresses interactive prompts during package installation (so it runs smoothly in a terminal).

---

### Step 1: Install Slurm and Munge
```bash
apt-get update -qq #Update apt-get with extremely quite mode
apt-get install -y -qq slurm-wlm munge libmunge2
```
- **slurm-wlm**: The Slurm Workload Manager (includes `slurmctld` for the controller and `slurmd` for the compute node).
- **munge / libmunge2**: A secure authentication service. Slurm uses Munge to verify that messages between the controller (`slurmctld`) and the compute node (`slurmd`) are legitimate.

---

### Step 2: Configure Munge (Authentication)
```bash
mkdir -p /etc/munge /var/log/munge /var/lib/munge /run/munge
if [ ! -f /etc/munge/munge.key ]; then
    dd if=/dev/urandom of=/etc/munge/munge.key bs=1 count=1024 2>/dev/null
fi
chown -R munge:munge ...
chmod 400 /etc/munge/munge.key
runuser -u munge -- /usr/sbin/munged
```
- Creates the required directories for Munge.
- Generates a **random 1024-byte encryption key** (`munge.key`) if one doesn't exist. This key is shared between cluster components to encrypt authentication tokens.
- Sets strict ownership (`munge` user) and permissions (`400`—read-only for the owner) for security.
- Kills any existing `munged` process and starts a fresh one as the `munge` user.

---

### Step 3: Create System Users & Directories
```bash
id -u slurm &>/dev/null || useradd -r -s /bin/false slurm
mkdir -p /var/spool/slurmctld /var/spool/slurmd /var/log/slurm
chown slurm:slurm /var/spool/slurmctld
```
- Creates the system user `slurm` (with no login shell) which runs the daemons.
- Creates spool directories for job states (`slurmctld`) and node caches (`slurmd`), and sets proper ownership.

```bash
HOSTNAME=$(hostname)
grep -q "$HOSTNAME" /etc/hosts || echo "127.0.0.1 $HOSTNAME" >> /etc/hosts
```
- Since Colab instances have dynamic hostnames, this adds `127.0.0.1 <hostname>` to `/etc/hosts`. This ensures the Slurm daemons can resolve the local machine back to itself without relying on external DNS.

---

### Step 4: Generate the Main Configuration (`/etc/slurm/slurm.conf`)
This is the heart of the setup. The script writes a minimal but fully functional configuration:

| Parameter | Value / Explanation |
| :--- | :--- |
| `ClusterName=colab-cluster` | A label for your cluster. |
| `SlurmctldHost=$HOSTNAME` | The host running the central controller (this machine). |
| `AuthType=auth/munge` | Uses the Munge key for security. |
| `StateSaveLocation` / `SpoolDir` | Defines where job states and node logs are stored. |
| `SchedulerType=sched/backfill` | Enables the "backfill" scheduling algorithm, which optimizes job packing. |
| `SelectType=select/cons_res`<br>`SelectTypeParameters=CR_Core` | Enables **resource selection by core**, allowing jobs to request specific numbers of CPU cores. |
| `SlurmdParameters=config_overrides` | Allows the node to accept some configuration updates without restarting. |
| **NodeName=$HOSTNAME** ... `CPUs=$(nproc)` | Defines the only compute node in the cluster: the current machine. `$(nproc)` dynamically fetches the total number of CPU cores available in Colab. |
| **PartitionName=debug** ... | Creates a partition (job queue) named "debug". All nodes belong to it, it is the default, and it has no time limit (`INFINITE`). |

---

### Step 5: Start the Slurm Daemons (Without systemd)
```bash
pkill slurmctld 2>/dev/null || true
pkill slurmd 2>/dev/null || true
/usr/sbin/slurmctld
/usr/sbin/slurmd
scontrol update NodeName="$HOSTNAME" State=RESUME
```
- Kills any leftover daemon processes from previous runs to avoid port conflicts.
- Starts `slurmctld` (the **manager/controller**) and `slurmd` (the **compute agent**).
- Colab environments do not use `systemd`, so the script starts them directly as background processes.
- Uses `scontrol` to force the node into a `RESUME` (idle/available) state, overriding the default `UNKNOWN` state set in the config.

---

### Step 6: Create a Regular User ("student")
```bash
id -u student &>/dev/null || useradd -m student
```
- Creates a non-privileged local user named `student` with a home directory (`-m`).
- This user has **no administrative rights** over the cluster, perfectly mimicking a real HPC environment where researchers submit jobs but cannot reconfigure the system.

---

### Final Verification
The script finishes by running `sinfo`, which prints the partition and node status. If everything is correct, you will see the node listed as `idle` or `down` (if misconfigured).

---

### How to Use the Finished Environment
Once the script completes, you have two distinct **roles** to practice with:

1. **The MANAGER (root or your current user)**: You have admin rights.
   - Run `sinfo` to check node status.
   - Run `squeue` to view all jobs.
   - Use `scontrol` to drain, resume, or reconfigure nodes.
   - Edit `/etc/slurm/slurm.conf` and run `scontrol reconfigure` to apply changes without restarting.

2. **The USER (`student`)**: A standard user with zero admin privileges.
   - Switch to them: `su - student`
   - Run an interactive job: `srun hostname`
   - Submit a batch script: `sbatch my_job.sh`
   - Check your own jobs: `squeue -u student`

### Important Caveats
- **Single-node only**: This uses `127.0.0.1` as the node address, so jobs cannot run across external machines.
- **Colab ephemeral**: If your Colab session disconnects, the processes will stop. You must rerun the script on a fresh runtime.
- **No systemd**: Daemons run in the background of your current terminal session. If the terminal closes, they will terminate.
