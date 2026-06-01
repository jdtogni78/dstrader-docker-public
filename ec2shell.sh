# AWS EC2 cli setup

function ainsts() {
  aws ec2 describe-instances --query "Reservations[].Instances[].{State:State.Name,Id:InstanceId,Type:InstanceType,Server:Tags[0].Value}" --output text
  aws ec2 describe-instances --query "Reservations[].Instances[].InstanceId" --output text> ~/.ec2allinst
  ainst tws
  ainst cron
}
function ainst() {
  server=$1
  aws ec2 describe-instances --filters Name=tag:server,Values="$server" --query "Reservations[].Instances[].{State:State.Name,Id:InstanceId,Type:InstanceType}" --output text
  aws ec2 describe-instances --filters Name=tag:server,Values="$server" --query "Reservations[].Instances[].InstanceId" --output text | tee ~/.ec2inst_"$server";
}
function aip() {
  server=$1
  ip=$(astr ip "$server") 2> /dev/null
  ssh-keygen -R $ip 2> /dev/null
  inst=$(astr inst "$server")
  aws ec2 describe-instances --instance-ids "$inst" --query "Reservations[*].Instances[*].PublicIpAddress" --output text | tee ~/.ec2ip_"$server"
}
function astart() {
  server=$1
  ainst $server
  inst=$(astr inst "$server")
  aws ec2 start-instances --instance-ids "$inst" --output text
  aws ec2 wait instance-status-ok --instance-ids "$inst" --output text
  aip $server
}
function astop() {
  server=$1
  inst=$(astr inst "$server")
  aws ec2 stop-instances --instance-ids $inst
  aws ec2 wait instance-stopped --instance-ids $inst
}
alias astopall='aws ec2 stop-instances --instance-ids `cat ~/.ec2inst`;aws ec2 wait instance-stopped --instance-ids  `cat ~/.ec2allinst`'
function astr() {
  what=$1
  server=$2
  cat ~/.ec2"$what"_"$server"
}
function assh() {
  server=$1
  astart $server
  ip=$(astr ip "$server")
  ssh -o StrictHostKeyChecking=accept-new -i ~/.ssh/dstrader.pem ubuntu@"$ip"
}
function avnc() {
  server=$1
  ip=$(astr ip "$server")
  open vnc://$ip
}
alias ascp='scp -i ~/.ssh/dstrader.pem '
function arsync() {
  server=$1
  shift
  astart $server
  ip=$(astr ip "$server")
  rsync -av -e "ssh -o StrictHostKeyChecking=accept-new -i ~/.ssh/dstrader.pem" ~/dev/dstrader-aws/dstrader/ ubuntu@"$ip":dstrader/ $*
}

