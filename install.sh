#!/bin/bash
#
# setup_slurm.sh
# Cai dat + khoi dong mot cluster Slurm 1-node tren Google Colab.
# Chay trong Colab Terminal (khong phai cell .ipynb):
#
#   chmod +x setup_slurm.sh
#   ./setup_slurm.sh
#
# Sau khi chay xong ban co 2 "vai tro" de thuc hanh:
#   - MANAGER: la user root/ban dang dung trong Terminal
#       sinfo, squeue, scontrol show node/job/partition,
#       scontrol update NodeName=... State=DRAIN/RESUME,
#       sua /etc/slurm/slurm.conf roi "scontrol reconfigure"
#   - USER: user "student" duoc tao san, khong co quyen quan tri
#       su - student
#       srun hostname
#       sbatch <script>.sh
#       squeue -u student
#
set -e
export DEBIAN_FRONTEND=noninteractive

echo "=== [1/6] Cai dat Slurm + Munge ==="
apt-get update -qq
apt-get install -y -qq slurm-wlm munge libmunge2

echo "=== [2/6] Cau hinh Munge (xac thuc noi bo slurmctld <-> slurmd) ==="
mkdir -p /etc/munge /var/log/munge /var/lib/munge /run/munge
if [ ! -f /etc/munge/munge.key ]; then
  dd if=/dev/urandom of=/etc/munge/munge.key bs=1 count=1024 2>/dev/null
fi
chown -R munge:munge /etc/munge /var/log/munge /var/lib/munge /run/munge
chmod 400 /etc/munge/munge.key
pkill munged 2>/dev/null || true
sleep 1
runuser -u munge -- /usr/sbin/munged

echo "=== [3/6] Tao user + thu muc cho Slurm ==="
id -u slurm &>/dev/null || useradd -r -s /bin/false slurm
mkdir -p /var/spool/slurmctld /var/spool/slurmd /var/log/slurm
chown slurm:slurm /var/spool/slurmctld
chown root:root /var/spool/slurmd

HOSTNAME=$(hostname)
grep -q "$HOSTNAME" /etc/hosts || echo "127.0.0.1 $HOSTNAME" >>/etc/hosts

echo "=== [4/6] Sinh /etc/slurm/slurm.conf (cluster 1 node) ==="
cat >/etc/slurm/slurm.conf <<EOF
ClusterName=colab-cluster
SlurmctldHost=$HOSTNAME
AuthType=auth/munge
SlurmUser=slurm
SlurmdUser=root
StateSaveLocation=/var/spool/slurmctld
SlurmdSpoolDir=/var/spool/slurmd
SlurmctldLogFile=/var/log/slurm/slurmctld.log
SlurmdLogFile=/var/log/slurm/slurmd.log
SchedulerType=sched/backfill
SelectType=select/cons_res
SelectTypeParameters=CR_Core
ProctrackType=proctrack/linuxproc
TaskPlugin=task/none
SlurmdParameters=config_overrides
# Định nghĩa hai node ảo
NodeName=main NodeAddr=127.0.0.1 CPUs=6 State=UNKNOWN
NodeName=mig  NodeAddr=127.0.0.1 CPUs=5 State=UNKNOWN

# Partition main
PartitionName=main Nodes=main Default=YES MaxTime=INFINITE State=UP

# Partition mig
PartitionName=mig  Nodes=mig  Default=NO  MaxTime=INFINITE State=UP
EOF

# NodeName=$HOSTNAME NodeAddr=127.0.0.1 CPUs=$(nproc) State=UNKNOWN
# PartitionName=debug Nodes=$HOSTNAME Default=YES MaxTime=INFINITE State=UP

echo "=== [5/6] Khoi dong slurmctld + slurmd (khong co systemd nen chay truc tiep) ==="
pkill slurmctld 2>/dev/null || true
pkill slurmd 2>/dev/null || true
sleep 1
/usr/sbin/slurmctld
sleep 2
/usr/sbin/slurmd
sleep 2
scontrol update NodeName="$HOSTNAME" State=RESUME 2>/dev/null || true

echo "=== [6/6] Tao user 'student' de thuc hanh vai tro user thuong ==="
id -u student &>/dev/null || useradd -m student

echo ""
echo "################################################"
echo " Xong. Kiem tra trang thai cluster:"
echo "################################################"
sinfo
