function prof = read_Profile_out(file_path)
% READ_PROFILE_OUT  Lee el archivo Profile.out de HYDRUS-1D.
%
%   prof = read_Profile_out(file_path)
%
% Salida:
%   prof.n      : [Nn x 1] índice de nodo
%   prof.z      : [Nn x 1] profundidad "depth" [cm] (positiva hacia abajo tal y como aparece en el archivo)
%   prof.THr    : [Nn x 1] contenido volumétrico residual THr [-]
%   prof.THs    : [Nn x 1] contenido volumétrico saturado THs [-]
%   prof.hs     : [Nn x 1] cabeza de presión en saturación hs [cm] (según definición de HYDRUS)
%   prof.Ks     : [Nn x 1] conductividad hidráulica saturada Ks [L/T]
%   prof.KsRel  : [Nn x 1] Ks/KsTop [-]
%   prof.Beta   : [Nn x 1] parámetro Beta [-]
%   prof.Ah     : [Nn x 1] factor Ah [-]
%   prof.AK     : [Nn x 1] factor AK [-]
%   prof.ATh    : [Nn x 1] factor ATh [-]
%
% Formato asumido (ejemplo):
%
%   ******* Program HYDRUS
%   ...
%
%       n      depth     THr       THs       hs       Ks        Ks/KsTop     Beta      Ah        AK        ATh
%
%       1      0.00     0.100     0.390       0.0   0.314E+02     1.000     0.000     1.000     1.000     1.000
%       ...
%     101     50.00     0.100     0.390       0.0   0.314E+02     1.000     0.000     1.000     1.000     1.000
%   end
%
% Si el número o el orden de columnas cambia, habrá que ajustar los índices
% en la sección de extracción de columnas.

    if nargin < 1 || isempty(file_path)
        file_path = 'Profile.out';
    end

    if ~isfile(file_path)
        error('read_Profile_out: no se encontró el archivo:\n  %s', file_path);
    end

    % Leer archivo completo como texto y partir en líneas
    txt   = fileread(file_path);
    lines = regexp(txt, '\r\n|\n', 'split');
    nL    = numel(lines);

    % --------- 1) Localizar la línea de cabecera con "depth" ---------
    header_idx = [];
    for i = 1:nL
        L = strtrim(lines{i});
        if contains(L, 'depth', 'IgnoreCase', true) && ...
           contains(L, 'THr',   'IgnoreCase', true) && ...
           contains(L, 'THs',   'IgnoreCase', true)
            header_idx = i;
            break;
        end
    end

    if isempty(header_idx)
        error('read_Profile_out: no se encontró la cabecera con "depth THr THs ..." en Profile.out.');
    end

    % La línea siguiente a la cabecera debe ser la primera línea de datos
    i = header_idx + 1;

    % --------- 2) Leer el bloque numérico hasta encontrar "end" ---------
    data_block = [];
    while i <= nL
        Lnum = strtrim(lines{i});

        if isempty(Lnum)
            i = i + 1;
            continue;
        end

        if strcmpi(Lnum, 'end')
            % Fin del bloque
            break;
        end

        % Solo intentamos leer líneas que empiecen por dígito, + o -
        if isempty(regexp(Lnum, '^[0-9\+\-]', 'once'))
            % Línea no numérica inesperada
            i = i + 1;
            continue;
        end

        nums = sscanf(Lnum, '%f');
        if isempty(nums)
            i = i + 1;
            continue;
        end

        data_block = [data_block; nums.']; %#ok<AGROW>
        i = i + 1;
    end

    if isempty(data_block)
        error('read_Profile_out: bloque de datos vacío en Profile.out.');
    end

    % --------- 3) Extraer columnas según el formato estándar ---------
    % Esperamos 11 columnas:
    %   1: n
    %   2: depth
    %   3: THr
    %   4: THs
    %   5: hs
    %   6: Ks
    %   7: Ks/KsTop
    %   8: Beta
    %   9: Ah
    %  10: AK
    %  11: ATh

    if size(data_block,2) < 11
        error('read_Profile_out: se esperaban al menos 11 columnas en Profile.out (se encontraron %d).', ...
              size(data_block,2));
    end

    node   = data_block(:,1);
    depth  = data_block(:,2);
    THr    = data_block(:,3);
    THs    = data_block(:,4);
    hs     = data_block(:,5);
    Ks     = data_block(:,6);
    KsRel  = data_block(:,7);
    Beta   = data_block(:,8);
    Ah     = data_block(:,9);
    AK     = data_block(:,10);
    ATh    = data_block(:,11);

    % --------- 4) Montar estructura de salida ---------
    prof = struct();
    prof.n     = node;   % índice de nodo
    prof.z     = depth;  % [cm], positiva hacia abajo (tal y como aparece en Profile.out)
    prof.THr   = THr;
    prof.THs   = THs;
    prof.hs    = hs;
    prof.Ks    = Ks;
    prof.KsRel = KsRel;
    prof.Beta  = Beta;
    prof.Ah    = Ah;
    prof.AK    = AK;
    prof.ATh   = ATh;
end