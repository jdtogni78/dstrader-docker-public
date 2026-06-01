echo Crontab
crontab cron_user


echo Logrotate
mkdir -p /var/log/dstrader/prod
mkdir -p /var/log/dstrader/stage
chmod 777 /var/log/dstrader/stage /var/log/dstrader/prod
cp logrotate /etc/logrotate.d/dstrader
