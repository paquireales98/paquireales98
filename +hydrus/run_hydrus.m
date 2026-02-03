function [ok, status, info] = run_hydrus(run_dir, C, varargin)
% RUN_HYDRUS  Ejecuta HYDRUS-1D en la carpeta run_dir y revisa el resultado.
%
% Uso:
%   [ok, status, info] = hydrus.run_hydrus(run_dir, C)
%   [ok, status, info] = hydrus.run_hydrus(run_dir, C, 'Name', Value, ...)
%
% Entradas:
%   run_dir : carpeta donde están los archivos de entrada de HYDRUS
%             (SELECTOR.IN, PROFILE.DAT, ATMOSPH.IN, HYDRUS1D.DAT, etc.)
%   C       : struct de configuración (config.m), se usa:
%               C.paths.hydrus_exec  -> ruta a H1D_CALC.exe
%
% Parámetros opcionales (Name-Value):
%   'Verbose'   : true/false (por defecto true). Muestra mensajes por pantalla.
%   'CleanOld'  : true/false (por defecto true). Borra salidas viejas básicas
%                 (Run_Inf.out, Profile.out, Nod_Inf.out, I_Check.out, etc.)
%
% Salidas:
%   ok      : lógico; true si la ejecución parece correcta, false si hubo error.
%   status  : código devuelto por system() (0 = sin error de sistema).
%   info    : struct con campos:
%               .cmd           : comando ejecutado
%               .system_output : texto devuelto por system()
%               .runinf_text   : contenido (parcial) de Run_Inf.out (si existe)
%               .has_error     : true si se detectan cadenas de error en Run_Inf.out
%               .error_lines   : líneas de Run_Inf.out donde aparece "error" o "*ERROR*"
%               .log_file      : ruta de un log de texto (run_hydrus_log.txt)
%
% Notas:
%   - Esta función SOLO ejecuta HYDRUS y comprueba el estado.
%     No lee todavía perfiles ni los integra en lazo cerrado (eso se hará aparte).
%   - Para usarlo como paquete, guarda este archivo en una carpeta "+hydrus"
%     y llama desde fuera como:  hydrus.run_hydrus(dir_run, conf).
% Crear LEVEL_01.DIR (requerido por HYDRUS)
level_file = fullfile(run_dir, 'LEVEL_01.DIR');
fid = fopen(level_file, 'w');
if fid > 0
    test_dir_win = strrep(run_dir, '/', '\');
    fprintf(fid, '%s', test_dir_win);
    fclose(fid);
end
    % ---------------- Parámetros opcionales ----------------
    p = inputParser;
    p.addParameter('Verbose',  true,  @(x)islogical(x) || isnumeric(x));
    p.addParameter('CleanOld', true,  @(x)islogical(x) || isnumeric(x));
    p.parse(varargin{:});
    Verbose  = logical(p.Results.Verbose);
    CleanOld = logical(p.Results.CleanOld);

    info = struct();
    ok   = false;   % inicial, se pondrá a true si todo va bien

    % ---------------- Comprobaciones básicas ----------------
    if ~isfield(C, 'paths') || ~isfield(C.paths, 'hydrus_exec')
        error('run_hydrus: C.paths.hydrus_exec no está definido en la configuración.');
    end

    exe = C.paths.hydrus_exec;
    if ~isfile(exe)
        error('run_hydrus: no se encontró el ejecutable HYDRUS en:\n%s', exe);
    end

    if ~isfolder(run_dir)
        error('run_hydrus: carpeta de ejecución no encontrada:\n%s', run_dir);
    end

    % Comprobar que al menos están los ficheros clave
    must_have = {'SELECTOR.IN','PROFILE.DAT','ATMOSPH.IN','HYDRUS1D.DAT'};
    for i = 1:numel(must_have)
        f = fullfile(run_dir, must_have{i});
        if ~isfile(f)
            error('run_hydrus: falta el archivo requerido: %s', f);
        end
    end

    % ---------------- Preparar LOG ----------------
    log_file = fullfile(run_dir, 'run_hydrus_log.txt');
    info.log_file = log_file;

    if Verbose
        fprintf('\n[run_hydrus] Directorio de ejecución:\n  %s\n', run_dir);
        fprintf('[run_hydrus] Ejecutable:\n  %s\n', exe);
    end

    % ---------------- Limpiar salidas antiguas (opcional) ----------------
    if CleanOld
        old_out = { ...
            'Run_Inf.out', ...
            'Profile.out', ...
            'Nod_Inf.out', ...
            'I_Check.out', ...
            'Balance.out', ...
            'Obs_Node.out', ...
            'T_Level.out', ...
            'A_Level.out' ...
        };
        for i = 1:numel(old_out)
            f = fullfile(run_dir, old_out{i});
            if isfile(f)
                try
                    delete(f);
                catch
                    % si no se puede borrar, lo avisamos pero no paramos
                    if Verbose
                        fprintf('[run_hydrus] Aviso: no se pudo borrar %s\n', f);
                    end
                end
            end
        end
    end

        % ---------------- Ejecutar HYDRUS ----------------
    oldDir = pwd;
    cleaner = onCleanup(@() cd(oldDir));
    cd(run_dir);

    % Construir el comando: inyectar un ENTER para evitar que HYDRUS espere en consola
    if ispc
        % Windows: echo. envía una línea en blanco (ENTER) al ejecutable
        cmd = sprintf('echo.| "%s"', exe);
    else
        % Por si algún día se ejecuta en otro SO, usar el comando "tal cual"
        cmd = sprintf('"%s"', exe);
    end
    info.cmd = cmd;

    if Verbose
        fprintf('[run_hydrus] Ejecutando comando:\n  %s\n', cmd);
    end

    t_start = tic;
    [status, sys_out] = system(cmd);
    elapsed_s = toc(t_start);

    info.system_output = sys_out;

    if Verbose
        fprintf('[run_hydrus] system() status = %d, tiempo = %.2f s\n', status, elapsed_s);
    end

    % Guardar log básico
    try
        fid_log = fopen(log_file, 'w');
        if fid_log > 0
            fprintf(fid_log, 'run_hydrus log\n');
            fprintf(fid_log, 'Fecha/hora: %s\n\n', datestr(now));
            fprintf(fid_log, 'Comando:\n%s\n\n', cmd);
            fprintf(fid_log, 'Status system(): %d\n', status);
            fprintf(fid_log, 'Tiempo (s): %.2f\n\n', elapsed_s);
            fprintf(fid_log, 'Salida de system():\n%s\n', sys_out);
            fclose(fid_log);
        end
    catch
        % si falla el log, no paramos
    end

    % ---------------- Analizar Run_Inf.out (si existe) ----------------
    runinf_file = fullfile(run_dir, 'Run_Inf.out');
    info.runinf_text = '';
    info.has_error   = false;
    info.error_lines = {};

    if isfile(runinf_file)
        try
            txt = fileread(runinf_file);
            info.runinf_text = txt;

            % Partir en líneas para buscar "ERROR"
            lines = regexp(txt, '\r\n|\n', 'split');

            err_idx = false(numel(lines),1);
            for i = 1:numel(lines)
                L = lower(strtrim(lines{i}));
                if contains(L, 'error') || contains(L, '*error*')
                    err_idx(i) = true;
                end
            end

            if any(err_idx)
                info.has_error   = true;
                info.error_lines = lines(err_idx);
                if Verbose
                    fprintf('[run_hydrus] Se han encontrado posibles errores en Run_Inf.out:\n');
                    for i = 1:sum(err_idx)
                        fprintf('    %s\n', info.error_lines{i});
                    end
                end
            else
                if Verbose
                    fprintf('[run_hydrus] Run_Inf.out no muestra líneas con "error".\n');
                end
            end

        catch ME
            if Verbose
                fprintf('[run_hydrus] No se pudo leer Run_Inf.out: %s\n', ME.message);
            end
        end
    else
        if Verbose
            fprintf('[run_hydrus] Aviso: no existe Run_Inf.out tras la ejecución.\n');
        end
    end

    % ---------------- Decidir ok / no ok ----------------
    % Criterio simple:
    %   - status == 0
    %   - no se han detectado errores en Run_Inf.out
    ok = (status == 0) && ~info.has_error;

    if Verbose
        if ok
            fprintf('[run_hydrus] Ejecución HYDRUS: OK.\n');
        else
            fprintf('[run_hydrus] Ejecución HYDRUS: PROBLEMAS DETECTADOS.\n');
        end
    end
end