{ ... }:

{
  mySystem.network.hosts = {
    nuwa = {
      address = "192.168.1.49";
      sshUser = "jesper";
      sshTty = true;
    };
    oracle = {
      address = "132.145.48.11";
      sshUser = "ubuntu";
    };
    gonggong = {
      address = "192.168.50.96";
      sshUser = "jesperls";
      sshTty = true;
    };
    frame = {
      address = "frame";
      sshUser = "steamos";
      sshTty = true;
    };
  };
}
