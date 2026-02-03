function results = loop(cfg, run_id)
run_dir = fullfile(cfg.paths.root_dir, "runs", run_id);

% --- Horizonte de simulación ---
dias = cfg.cultivo.etapa.L_ini + cfg.cultivo.etapa.L_des + ...
        cfg.cultivo.etapa.L_med + cfg.cultivo.etapa.L_fin;
N = dias * 24;  % horas

% --- Series climáticas y FAO-56 ---
cl = clima.load_timeseries(cfg);       % struct con ET0(k), P(k), RH, T, u2...
[fao, Zr_series] = fao.kc_curve(cfg, dias); % Kc(t) y Zr(t)
% dual Kc -> ETc, Tpot, Evap por hora
[ETc, Tpot, Evap] = fao.dualkc_ETc(cfg, cl, fao, Zr_series);

% --- Estados/estimador ---
Dr = 0;                                  % inicia sin agotamiento
est = estimador.ekf_state('init', cfg);  % estructura del EKF

% --- Control ---
u = zeros(N,1);                          % mm/h (control de riego)

for k = 1:N
    % 1) Decisión de riego (manual/histeresis/SMPC)
    switch lower(cfg.controlador.tipo)
        case "histeresis"
            u(k) = control.step_histeresis(Dr, cfg);
        case "mpc"
            u(k) = control.step_smpc(k, Dr, cl, cfg); % stub
        otherwise
            u(k) = 0; % manual -> podés sobreescribir según cfg.atmosph_in.irrigation_events
    end

    % 2) Escribir ATMOSPH.IN para la hora k
    hydrus.write_ATMOSPH_IN_hour(run_dir, k, cl, Tpot(k), Evap(k), u(k), cfg);

    % 3) Ejecutar HYDRUS (corre 1 hora)
    hydrus.run(cfg.paths.hydrus_exec, run_dir);

    % 4) Leer salidas de HYDRUS y pasar estado a IC (recedente)
    out = hydrus.read_outputs(run_dir, cfg);
    hydrus.carry_state_to_IC(run_dir);  % copia h(z) final a IC de la próxima hora

    % 5) Actualizar Dr y el EKF (usa θrz y DP reales de HYDRUS)
    [Dr, est] = estimador.ekf_state('update', est, out, cfg);

    % 6) Log
    sim.log_step(run_dir, k, Dr, u(k), out);
end

results = []; % si querés devolver agregados
end